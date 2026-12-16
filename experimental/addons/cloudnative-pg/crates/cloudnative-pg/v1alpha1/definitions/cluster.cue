import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

cluster: {
	type:        "component"
	alias:       "Postgres Cluster"
	description: "A PostgreSQL cluster run by CloudNativePG: a primary and streaming replicas with automatic failover, an app database whose credentials the operator keeps in a Secret, and WAL archiving to an object store for backups and point-in-time recovery."
	attributes: {
		workload: {
			definition: {
				apiVersion: "postgresql.cnpg.io/v1"
				kind:       "Cluster"
			}
			type: "clusters.postgresql.cnpg.io"
		}
		status: {
			healthPolicy: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c.status}, "Unknown"][0]
				_archiving: [for c in *context.output.status.conditions | [] if c.type == "ContinuousArchiving" {c.status}, "Unknown"][0]
				_roles: [for r in *context.output.spec.managed.roles | [] {r.name}]
				_reconciled: *context.output.status.managedRolesStatus.byStatus.reconciled | []
				_rolesDone: len([for r in _roles if len([for x in _reconciled if x == r {x}]) == 0 {r}]) == 0
				isHealth: _ready == "True" && (*context.output.status.phase | "") == "Cluster in healthy state" && _archiving != "False" && _rolesDone
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_store: [for p in *context.output.spec.plugins | [] if p.isWALArchiver != _|_ if p.isWALArchiver {p.parameters.barmanObjectName}, ""][0]
				_archiving: [for c in *_s.conditions | [] if c.type == "ContinuousArchiving" if c.status == "False" {[if c.message != _|_ {c.message}, if c.reason != _|_ {c.reason}, "unknown"][0]}]
				_count: "\(*_s.readyInstances | 0)/\(*_s.instances | context.output.spec.instances) instances ready"
				_phase: *_s.phase | ""
				_roles: [for r in *context.output.spec.managed.roles | [] {r.name}]
				_reconciled: *_s.managedRolesStatus.byStatus.reconciled | []
				_failing: [for r, e in *_s.managedRolesStatus.cannotReconcile | {} if len(e) > 0 {"\(r): \(e[0])"}]
				_waiting: [for r in _roles if len([for x in _reconciled if x == r {x}]) == 0 {r}]
				message: [
					if len(_archiving) > 0 {"WAL archiving to \(_store) failing: \(_archiving[0])"},
					if len(_failing) > 0 {"role \(_failing[0])"},
					if _phase == "Cluster in healthy state" if len(_waiting) > 0 {"\(_count), waiting for role \(_waiting[0])"},
					if _phase == "Cluster in healthy state" {"\(_count), primary \(*_s.currentPrimary | "unknown")"},
					if _phase != "" if _s.phaseReason != _|_ {"\(_phase): \(_s.phaseReason) (\(_count))"},
					if _phase != "" {"\(_phase) (\(_count))"},
					"Waiting for CloudNativePG to report the cluster",
				][0]
				"""#
			details: #"""
				$n: context.output.metadata.name
				$ns: context.output.metadata.namespace
				$initdb: *context.output.spec.bootstrap.initdb | {}
				host: "\($n)-rw.\($ns).svc"
				readHost: "\($n)-ro.\($ns).svc"
				secret: *$initdb.secret.name | "\($n)-app"
				if context.output.status.currentPrimary != _|_ {primary: context.output.status.currentPrimary}
				if context.output.status.image != _|_ {image: context.output.status.image}
				for p in *context.output.spec.plugins | [] if p.isWALArchiver != _|_ if p.isWALArchiver {objectStore: p.parameters.barmanObjectName}
				"""#
		}
	}
}

template: {
	// The Barman Cloud Plugin, which archives WAL and takes backups to an ObjectStore.
	let Plugin = "barman-cloud.cloudnative-pg.io"
	let Recovery = parameter.bootstrap.recovery

	// Without a bootstrap, a new cluster with the app database and owner.
	let Initdb = *parameter.bootstrap.initdb | {database: "app", owner: "app"}
	let Roles = *parameter.roles | []

	// CloudNativePG lets no role but the owner connect to the app database, so each sign-in role is made with the
	// cluster and given CONNECT there; the operator then keeps it like any other.
	let Connect = [for r in Roles if r.login for q in [
		"CREATE ROLE \"\(r.name)\" LOGIN \([if r.inherit {"INHERIT"}, "NOINHERIT"][0])",
		"GRANT CONNECT ON DATABASE \"\(Initdb.database)\" TO \"\(r.name)\"",
	] {q}]

	// Login roles, each with the Secret its password and connection string are made in.
	let Logins = [for r in Roles if r.login {
		name:   r.name
		secret: *r.secret | "\(context.name)-\(strings.Replace(r.name, "_", "-", -1))"
	}]

	output: {
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "Cluster"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			instances: parameter.instances
			if parameter.image != _|_ {imageName: parameter.image}
			if parameter.image == _|_ {
				imageCatalogRef: {apiGroup: "postgresql.cnpg.io", kind: "ClusterImageCatalog", name: "cloudnative-pg", major: parameter.postgresVersion}
			}
			storage: {
				size: parameter.storage.size
				if parameter.storage.class != _|_ {storageClass: parameter.storage.class}
			}
			if parameter.walStorage != _|_ {
				walStorage: {
					size: parameter.walStorage.size
					if parameter.walStorage.class != _|_ {storageClass: parameter.walStorage.class}
				}
			}
			if parameter.resources != _|_ {resources: parameter.resources}
			if parameter.parameters != _|_ {postgresql: parameters: parameter.parameters}
			enableSuperuserAccess: parameter.superuserAccess
			// A budget over a single instance blocks every node drain.
			enablePDB: *parameter.podDisruptionBudget | parameter.instances > 1
			if Recovery == _|_ {
				bootstrap: initdb: {
					database: Initdb.database
					owner:    Initdb.owner
					if Initdb.secret != _|_ {secret: name: Initdb.secret}
					if len(Connect) > 0 || parameter.postInitSQL != _|_ {
						postInitApplicationSQL: [for q in Connect {q}, for q in *parameter.postInitSQL | [] {q}]
					}
				}
			}
			if Recovery != _|_ {
				bootstrap: recovery: {
					source: "origin"
					if Recovery.targetTime != _|_ {recoveryTarget: targetTime: Recovery.targetTime}
				}
				externalClusters: [{
					name: "origin"
					plugin: {name: Plugin, parameters: {barmanObjectName: Recovery.objectStore, serverName: Recovery.cluster}}
				}]
			}
			if parameter.backup != _|_ {
				plugins: [{
					name:          Plugin
					isWALArchiver: true
					parameters: {
						barmanObjectName: parameter.backup.objectStore
						if parameter.backup.serverName != _|_ {serverName: parameter.backup.serverName}
					}
				}]
			}
			if len(Roles) > 0 {
				managed: roles: [for r in Roles {
					name:    r.name
					ensure:  "present"
					login:   r.login
					inherit: r.inherit
					if r.inRoles != _|_ {inRoles: r.inRoles}
					for l in Logins if l.name == r.name {passwordSecret: name: l.secret}
				}]
			}
			if parameter.nodeSelector != _|_ || parameter.tolerations != _|_ {
				affinity: {
					if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
					if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
				}
			}
		}
	}

	if parameter.monitoring {
		outputs: "pod-monitor": {
			apiVersion: "monitoring.coreos.com/v1"
			kind:       "PodMonitor"
			metadata: {
				name:      context.name
				namespace: context.namespace
			}
			spec: {
				selector: matchLabels: "cnpg.io/cluster": context.name
				podMetricsEndpoints: [{port: "metrics"}]
			}
		}
	}

	// Each login role's password is made in its Secret by a Job, once, and never passes through the Application. The
	// Secret is basic-auth, as CloudNativePG reads a role's password, plus uri: the whole connection string to the
	// app database through the read-write Service, encrypted (sslmode=require).
	if len(Logins) > 0 {
		let SA = "\(context.name)-roles"
		let Script = """
			set -eu
			make() {
				if kubectl -n "$POD_NAMESPACE" get secret "$1" -o name >/dev/null 2>&1; then
					echo "kept: $1"
					return
				fi
				d=$(mktemp -d)
				printf %s "$2" >"$d/username"
				head -c 1024 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 32 >"$d/password"
				printf 'postgresql://%s:%s@%s:5432/%s?sslmode=require' "$2" "$(cat "$d/password")" "$HOST" "$DATABASE" >"$d/uri"
				kubectl -n "$POD_NAMESPACE" create secret generic "$1" --type=kubernetes.io/basic-auth --from-file="$d/username" \\
					--from-file="$d/password" --from-file="$d/uri" --dry-run=client -o yaml |
					kubectl label --local -f - cnpg.io/reload=true -o yaml | kubectl -n "$POD_NAMESPACE" create -f - >/dev/null
				rm -rf "$d"
				echo "made: $1"
			}
			
			""" + strings.Join([for l in Logins {"make \(l.secret) \(l.name)"}], "\n")
		let Job = {
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {
				namespace: context.namespace
				// Kubernetes orphans a Job's pods when it is deleted with no propagation given; this takes them with it.
				finalizers: ["foregroundDeletion"]
			}
			spec: {
				// A Job past its backoffLimit stays failed under the same name, so the cluster would wait for good.
				backoffLimit: 1000
				template: spec: {
					serviceAccountName: SA
					restartPolicy:      "OnFailure"
					securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
					containers: [{
						name: "roles"
						// Pinned by digest: kubectl.
						image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
						command: ["sh", "-c", Script]
						env: [
							{name: "HOME", value: "/tmp"},
							{name: "TMPDIR", value: "/tmp"},
							{name: "POD_NAMESPACE", valueFrom: fieldRef: fieldPath: "metadata.namespace"},
							{name: "HOST", value: "\(context.name)-rw.\(context.namespace).svc"},
							{name: "DATABASE", value: Initdb.database},
						]
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
						volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
					}]
					volumes: [{name: "tmp", emptyDir: medium: "Memory"}]
				}
			}
		}

		// A Job's pod template can't change, so other roles or another database is another Job.
		let Hash = strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Job))), 0, 10)
		outputs: {
			// The Job controller labels its pods with its name, 63 characters at most.
			"roles-job": Job & {metadata: name: "\([if len(context.name) > 46 {strings.SliceRunes(context.name, 0, 46)}, context.name][0])-roles-\(Hash)"}
			"roles-account": {
				apiVersion: "v1"
				kind:       "ServiceAccount"
				metadata: {name: SA, namespace: context.namespace}
			}
			// RBAC can't narrow create to a name, so the Job may create any Secret here; it reads only its own.
			"roles-role": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: SA, namespace: context.namespace}
				rules: [
					{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
					{apiGroups: [""], resources: ["secrets"], resourceNames: [for l in Logins {l.secret}], verbs: ["get"]},
				]
			}
			"roles-binding": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: SA, namespace: context.namespace}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: SA}
				subjects: [{kind: "ServiceAccount", name: SA, namespace: context.namespace}]
			}
		}
	}

	errs: [
		if Recovery != _|_ if parameter.backup != _|_ if parameter.backup.objectStore == Recovery.objectStore if *parameter.backup.serverName | context.name == Recovery.cluster {
			"backup would archive into \(Recovery.objectStore)/\(Recovery.cluster), the backups it restores from: give backup a serverName of its own"
		},
		if Recovery != _|_ if parameter.postInitSQL != _|_ {
			"postInitSQL runs only when a new database is made, not on a cluster restored from backups"
		},
		for i, r in Roles for j, o in Roles if j > i if o.name == r.name {"roles: \(r.name) is listed twice"},
		for r in Roles if r.name == "postgres" || r.name == "streaming_replica" || r.name == Initdb.owner {
			"roles: \(r.name) is CloudNativePG's own; name another role"
		},
		for r in Roles if !r.login if r.secret != _|_ {"roles: \(r.name) can't sign in, so it has no Secret"},
		for i, a in Logins for j, b in Logins if j > i if a.secret == b.secret {"roles: \(a.name) and \(b.name) both use Secret \(a.secret)"},
	]

	parameter: {
		// +usage=Postgres instances: one primary, the rest streaming replicas that take over if it fails. Three is the usual for production
		// +ui:label=Instances
		instances: *1 | int & >=1
		// +usage=Postgres major version, from the addon's image catalog, which keeps it on the newest minor the addon release pins. Default: 18
		// +ui:label=Postgres Version
		postgresVersion: *18 | 15 | 16 | 17 | 19
		// +usage=A Postgres image of your own, in place of the catalog's, such as one with an extension built in. It must be built for CloudNativePG (see its postgres-containers). Postgres Version is then ignored
		// +ui:advanced
		// +ui:label=Image
		// +ui:placeholder=ghcr.io/cloudnative-pg/postgresql:18.7-standard-trixie
		image?: string
		// +usage=Each instance's data volume
		// +ui:label=Storage
		storage: {
			// +usage=Size of each instance's volume. It can grow later if the storage class allows expansion, never shrink
			// +ui:label=Size
			// +ui:type=Memory
			size: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass for the volumes. Default: the cluster's default class
			// +ui:label=Storage Class
			class?: string
		}
		// +usage=A volume of its own for each instance's WAL, apart from its data, so a burst of writes can't fill the data volume. Can be added later, not removed
		// +ui:advanced
		// +ui:label=WAL Storage
		walStorage?: {
			// +usage=Size of each instance's WAL volume
			// +ui:label=Size
			// +ui:type=Memory
			size: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass for the WAL volumes. Default: the cluster's default class
			// +ui:label=Storage Class
			class?: string
		}
		// +usage=CPU and memory for each instance. Postgres sizes its caches from its parameters, not from the limit, so set shared_buffers to match
		// +ui:label=Resources
		resources?: {
			// +usage=What it is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
			// +usage=The most it may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=Postgres settings, by name, such as max_connections or shared_buffers. CloudNativePG refuses the ones it manages itself
		// +ui:advanced
		// +ui:label=Postgres Parameters
		parameters?: [string]: string
		// +usage=How the cluster starts: a new, empty database (initdb), or restored from another cluster's backups (recovery). Default: initdb, with a database and owner named app
		// +ui:oneOf
		// +ui:label=Bootstrap
		bootstrap?: close({
			// +usage=Start empty, with one database and the role that owns it. The operator keeps the role's credentials in a Secret named for the cluster with -app after it
			// +ui:label=New Database
			initdb: {
				// +usage=The database to create. Default: app
				// +ui:label=Database
				database: *"app" | string
				// +usage=The role that owns it, which apps connect as. Default: app
				// +ui:label=Owner
				owner: *"app" | string
				// +usage=An existing basic-auth Secret holding the owner's username and password, in place of the one the operator generates
				// +ui:advanced
				// +ui:label=Owner Secret
				secret?: string
			}
		}) | close({
			// +usage=Start from another cluster's backups in an object store, to the latest WAL or a point in time
			// +ui:label=Restore From Backup
			recovery: {
				// +usage=The object-store component holding the backups
				// +ui:label=Object Store
				objectStore: string
				// +usage=The cluster whose backups to restore: its name, or the serverName its backup set
				// +ui:label=Cluster
				cluster: string
				// +usage=Restore up to this time, as RFC 3339 (2026-12-11T10:00:00Z). Default: the latest WAL archived
				// +ui:label=Target Time
				// +ui:placeholder=2026-12-11T10:00:00Z
				targetTime?: =~"^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?(Z|[+-][0-9]{2}:?[0-9]{2})?$"
			}
		})
		// +usage=SQL run once in the app database, as the superuser, when the cluster is first made: roles without sign-in, schemas, default privileges. It never runs again, and holds no passwords: sign-in roles go in Roles
		// +ui:advanced
		// +ui:section=Access
		// +ui:label=Setup SQL
		postInitSQL?: [...string]
		// +usage=Roles CloudNativePG keeps in step. Each one that signs in gets a password, made once in a Secret of its own with its username, password and uri, the whole connection string to the app database
		// +ui:advanced
		// +ui:section=Access
		// +ui:label=Roles
		roles?: [...{
			// +usage=The role's name in Postgres
			// +ui:label=Name
			name: =~"^[a-z_][a-z0-9_]{0,62}$"
			// +usage=Whether it signs in. Off, it is a group role others are granted
			// +ui:label=Sign In
			login: *true | bool
			// +usage=Whether it has the privileges of the roles it is in without SET ROLE
			// +ui:label=Inherit
			inherit: *true | bool
			// +usage=Roles it is a member of, such as ones Setup SQL makes
			// +ui:label=Member Of
			inRoles?: [...string]
			// +usage=The Secret its password and connection string are made in. Default: the cluster's name, a dash, and the role's with dashes for underscores
			// +ui:label=Secret
			secret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}]
		// +usage=Archive WAL continuously to an object store, so the cluster can be backed up and restored to any point in time. Needs the addon's backups on
		// +ui:label=Backup
		backup?: {
			// +usage=The object-store component to archive into, in this namespace
			// +ui:label=Object Store
			objectStore: string
			// +usage=The folder the cluster archives under in the store. Default: the cluster's name. A cluster restored from backups in the same store needs one of its own
			// +ui:advanced
			// +ui:label=Server Name
			serverName?: string
		}
		// +usage=Let the postgres superuser sign in over the network, with a password the operator keeps in a Secret named for the cluster with -superuser after it. Off, the superuser has no password
		// +ui:advanced
		// +ui:label=Superuser Access
		superuserAccess: *false | bool
		// +usage=A PodMonitor for the cluster's metrics. Needs the prometheus addon, whose Prometheus picks up every PodMonitor
		// +ui:label=Monitoring
		// +ui:requiresAddon=prometheus
		monitoring: *false | bool
		// +usage=A PodDisruptionBudget keeping the primary up through node drains. Default: on with more than one instance, off with one, where it would block every drain
		// +ui:advanced
		// +ui:label=Pod Disruption Budget
		podDisruptionBudget?: bool
		// +usage=Run the instances only on nodes with these labels
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the instances tolerate, so they can run on nodes kept for databases
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key; leave empty with operator Exists to tolerate every taint
			key?: string
			// +usage=Equal matches the taint's value; Exists matches any value
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			value?: string
			// +usage=Taint effect to tolerate; leave empty for every effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
	}
}
