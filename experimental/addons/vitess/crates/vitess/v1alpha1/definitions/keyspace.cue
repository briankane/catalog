import (
	"list"
	"strings"
)

keyspace: {
	type:        "trait"
	alias:       "Vitess Keyspace"
	description: "Adds a keyspace to a Vitess cluster component, as a trait of its own, so a team can own its keyspace's settings beside a cluster another team runs. It takes the cluster's cells, placement and lockserver, and refuses a keyspace the cluster component already lists. The cluster component's status reports its shards and tablets."
	attributes: {
		appliesToWorkloads: ["vitessclusters.planetscale.com"]
		podDisruptive: false
	}
}

template: {
	// The cluster's own settings, read from what its component renders: the dashboard carries its placement and
	// lockserver flags, as every Vitess pod of the cluster does.
	let O = context.output
	let Dash = *O.spec.vitessDashboard | {}
	let A = *O.metadata.annotations | {}
	let Cells = [for c in *O.spec.cells | [] {c.name}]
	let Have = [for x in *O.spec.keyspaces | [] {x.name}]
	let Prepared = (*A["vitess.oam.dev/mysql-84-prepared"] | "") == "true"
	let Monitoring = (*A["vitess.oam.dev/monitoring"] | "") == "true"
	let TopoFlags = {for f, v in *Dash.extraFlags | {} if f != "security-policy" {(f): v}}
	let Placement = {
		if Dash.tolerations != _|_ {tolerations: Dash.tolerations}
		if Dash.affinity != _|_ {affinity: Dash.affinity}
	}
	let Topo = {
		if Dash.extraVolumes != _|_ {extraVolumes: Dash.extraVolumes}
		if Dash.extraVolumeMounts != _|_ {extraVolumeMounts: Dash.extraVolumeMounts}
	}
	let k = parameter
	let Pool = {
		cell:  string
		type:  string
		count: int
		out: {
			"cell":   cell
			"type":   type
			replicas: count
			vttablet: {
				extraFlags: {"db-charset": "utf8mb4", TopoFlags}
				resources: [if k.resources != _|_ if k.resources.vttablet != _|_ {k.resources.vttablet}, {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "256Mi"}][0]
			}
			mysqld: {
				resources: [if k.resources != _|_ if k.resources.mysqld != _|_ {k.resources.mysqld}, {requests: {cpu: "100m", memory: "512Mi"}, limits: memory: "1Gi"}][0]
				if Prepared {configOverrides: "innodb_fast_shutdown=0"}
			}
			if Monitoring {mysqldExporter: resources: {requests: {cpu: "10m", memory: "32Mi"}, limits: memory: "128Mi"}}
			dataVolumeClaimTemplate: {
				accessModes: ["ReadWriteOnce"]
				resources: requests: storage: k.storage.size
				if k.storage.class != _|_ {storageClassName: k.storage.class}
			}
			Placement
			Topo
		}
	}
	let Template = {
		databaseInitScriptSecret: {name: "\(context.name)-init-db", key: "init_db.sql"}
		tabletPools: [
			for c in Cells {(Pool & {cell: c, type: "replica", count: k.tablets.replicas}).out},
			if k.tablets.rdonly > 0 for c in Cells {(Pool & {cell: c, type: "rdonly", count: k.tablets.rdonly}).out},
		]
	}

	patch: spec: {
		// +patchKey=name
		keyspaces: [{
			name:             k.name
			durabilityPolicy: k.durability
			turndownPolicy:   "RequireIdle"
			if k.databaseName != _|_ {databaseName: k.databaseName}
			vitessOrchestrator: {
				resources: {requests: {cpu: "50m", memory: "128Mi"}, limits: memory: "128Mi"}
				if len(TopoFlags) > 0 {extraFlags: TopoFlags}
				Placement
				Topo
			}
			partitionings: [
				{equal: {parts: k.shards, shardTemplate: Template}},
				if k.reshardTo != _|_ {equal: {parts: k.reshardTo, shardTemplate: Template}},
			]
		}]
	}

	errs: [
		if list.Contains(Have, k.name) {"keyspace \(k.name) is in the cluster component's keyspaces already: set it in one place, the component's keyspaces or this trait"},
		if k.durability == "semi_sync" && k.tablets.replicas < 2 {"keyspace \(k.name) is semi_sync with \(k.tablets.replicas) replica tablet: the primary needs a replica to acknowledge each write, so give it 2 or more, or durability none"},
		if k.reshardTo != _|_ if k.reshardTo == k.shards {"keyspace \(k.name) reshards to \(k.shards) shards, which it has: set reshardTo to another count, or leave it out"},
		if strings.HasPrefix(k.name, "vt_") || k.name == "_vt" {"keyspace \(k.name) takes a name Vitess keeps for itself"},
	]

	parameter: {
		// +usage=Keyspace name, which never changes
		// +ui:label=Name
		// +ui:placeholder=commerce
		name: =~"^[a-z0-9]([_a-z0-9]*[a-z0-9])?$"
		// +usage=Shards, split evenly by key range: 1 for an unsharded keyspace. Change it only through reshardTo, as the addon's policy refuses a change in place, which would drop the data. Default: 1
		// +ui:label=Shards
		shards: *1 | int & >=1 & <=256
		// +usage=Shards to reshard to: the operator brings them up beside the current ones; the vreplication step copies the data and switches traffic over; then set shards to this and take reshardTo out
		// +ui:label=Reshard To
		reshardTo?: int & >=1 & <=256
		// +usage=Tablets in each shard, in each cell
		// +ui:label=Tablets
		tablets: {
			// +usage=Replica tablets, one of which is the primary. Default: 2
			// +ui:label=Replicas
			replicas: *2 | int & >=1
			// +usage=Read-only tablets, for analytics and backups, never primary. Default: 0
			// +ui:label=Read Only
			rdonly: *0 | int & >=0
		}
		// +usage=semi_sync has the primary wait for a replica to take each write, so a failover loses nothing; none doesn't wait. Default: semi_sync
		// +ui:label=Durability
		// +ui:optionLabel=semi_sync:Semi-sync
		// +ui:optionLabel=none:None
		durability: *"semi_sync" | "none"
		// +usage=Each tablet's data volume
		// +ui:label=Storage
		storage: {
			// +usage=Size of each tablet's volume, such as 10Gi. Default: 10Gi
			// +ui:label=Size
			// +ui:type=Memory
			size: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass of the volumes. Default: the cluster's default
			// +ui:label=Storage Class
			class?: string
		}
		// +usage=CPU and memory for each tablet's vttablet and mysqld. Default: vttablet 100m and 256Mi; mysqld 100m and 512Mi, 1Gi at most
		// +ui:advanced
		// +ui:label=Resources
		resources?: {
			// +usage=vttablet's
			// +ui:label=vttablet
			vttablet?: {
				// +usage=What it is guaranteed
				// +ui:label=Requests
				requests?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:placeholder=100m
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=256Mi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
				// +usage=The most it may use
				// +ui:label=Limits
				limits?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:placeholder=500m
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=512Mi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
			}
			// +usage=mysqld's
			// +ui:label=mysqld
			mysqld?: {
				// +usage=What it is guaranteed
				// +ui:label=Requests
				requests?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:placeholder=100m
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=256Mi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
				// +usage=The most it may use
				// +ui:label=Limits
				limits?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:placeholder=500m
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=512Mi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
			}
		}
		// +usage=The MySQL database the keyspace's shards hold. Default: vt_ and the keyspace's name
		// +ui:advanced
		// +ui:label=Database Name
		databaseName?: string
	}
}
