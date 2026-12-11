import (
	"list"
	"strings"
)

database: {
	type:        "component"
	alias:       "Postgres Database"
	description: "A database of the Application's own inside a Postgres cluster another component or Application runs, owned by a role whose password CloudNativePG generates, and can rotate, into a Secret the app reads."
	attributes: {
		workload: {
			definition: {
				apiVersion: "postgresql.cnpg.io/v1"
				kind:       "Database"
			}
			type: "databases.postgresql.cnpg.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.applied | false) && (*context.outputs.owner.status.applied | false)
				"""#
			customStatus: #"""
				_db: *context.output.status | {}
				_role: *context.outputs.owner.status | {}
				_name: context.output.spec.name
				_owner: context.output.spec.owner
				message: [
					if _role.applied != _|_ if !_role.applied if _role.message != _|_ {"Role \(_owner): \(_role.message)"},
					if _db.applied != _|_ if !_db.applied if _db.message != _|_ {"Database \(_name): \(_db.message)"},
					if (*_db.applied | false) && (*_role.applied | false) {"Database \(_name), owned by \(_owner)"},
					"Waiting for CloudNativePG to apply database \(_name)",
				][0]
				"""#
			details: #"""
				database: context.output.spec.name
				owner: context.output.spec.owner
				secret: *context.outputs.owner.status.password.secretName | "\(context.outputs.owner.metadata.name)-password"
				host: "\(context.output.spec.cluster.name)-rw.\(context.output.metadata.namespace).svc"
				"""#
		}
	}
}

template: {
	// Postgres folds unquoted names to lower case and reads a hyphen as minus, so a component's name becomes a
	// database name with underscores.
	let Name = *parameter.name | strings.Replace(context.name, "-", "_", -1)
	let Owner = *parameter.owner.name | Name
	let Reclaim = parameter.reclaim

	output: {
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "Database"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			cluster: name: parameter.cluster
			name:                  Name
			owner:                 Owner
			ensure:                "present"
			databaseReclaimPolicy: Reclaim
			if parameter.extensions != _|_ {
				extensions: [for e in parameter.extensions {
					name: e.name
					if e.version != _|_ {version: e.version}
					ensure: "present"
				}]
			}
			if parameter.schemas != _|_ {
				schemas: [for s in parameter.schemas {name: s, owner: Owner, ensure: "present"}]
			}
		}
	}

	outputs: owner: {
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "DatabaseRole"
		metadata: {
			name:      "\(context.name)-owner"
			namespace: context.namespace
		}
		spec: {
			cluster: name: parameter.cluster
			name:                      Owner
			login:                     true
			ensure:                    "present"
			databaseRoleReclaimPolicy: Reclaim
			password: {
				mode: "generate"
				if parameter.owner.rotate != _|_ {duration: parameter.owner.rotate}
			}
		}
	}

	errs: [if list.Contains(["postgres", "template0", "template1"], Name) {"database \(Name): postgres, template0 and template1 belong to the cluster"}]

	parameter: {
		// +usage=The Postgres cluster to create it in: a cluster component's name. It must be in this Application's namespace
		// +ui:label=Cluster
		cluster: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The database's name. Default: the component's name, with hyphens as underscores
		// +ui:label=Name
		name?: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
		// +usage=The role that owns the database, which the app connects as. CloudNativePG generates its password into a Secret named for the component with -owner-password after it, with username, password and pgpass keys
		// +ui:label=Owner
		owner?: {
			// +usage=The role's name. Default: the database's name
			// +ui:label=Name
			name?: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
			// +usage=Rotate the password this often, such as 720h: the operator writes a new one into the Secret a week before (or half the period, if shorter). Default: never rotated
			// +ui:label=Rotate Every
			// +ui:type=Duration
			rotate?: =~"^([0-9]+(\\.[0-9]+)?(h|m|s))+$"
		}
		// +usage=Extensions to create in the database, which the cluster's image must carry
		// +ui:advanced
		// +ui:label=Extensions
		extensions?: [...{
			// +usage=The extension, such as pg_trgm or vector
			// +ui:label=Name
			name: string
			// +usage=The version to install. Default: the image's default
			// +ui:label=Version
			version?: string
		}]
		// +usage=Schemas to create, owned by the owner
		// +ui:advanced
		// +ui:label=Schemas
		schemas?: [...=~"^[a-zA-Z_][a-zA-Z0-9_]*$"]
		// +usage=What happens to the database and its owner when the component goes: retain leaves both in the cluster, delete drops them, data and all. Default: retain
		// +ui:label=When Removed
		// +ui:optionLabel=retain:Keep the database
		// +ui:optionLabel=delete:Drop the database
		reclaim: *"retain" | "delete"
	}
}
