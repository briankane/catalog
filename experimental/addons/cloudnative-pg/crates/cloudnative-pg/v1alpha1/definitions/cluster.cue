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
				isHealth: _ready == "True" && (*context.output.status.phase | "") == "Cluster in healthy state" && _archiving != "False"
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_store: [for p in *context.output.spec.plugins | [] if p.isWALArchiver != _|_ if p.isWALArchiver {p.parameters.barmanObjectName}, ""][0]
				_archiving: [for c in *_s.conditions | [] if c.type == "ContinuousArchiving" if c.status == "False" {[if c.message != _|_ {c.message}, if c.reason != _|_ {c.reason}, "unknown"][0]}]
				_count: "\(*_s.readyInstances | 0)/\(*_s.instances | context.output.spec.instances) instances ready"
				_phase: *_s.phase | ""
				message: [
					if len(_archiving) > 0 {"WAL archiving to \(_store) failing: \(_archiving[0])"},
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
			if parameter.bootstrap.initdb != _|_ {
				bootstrap: initdb: {
					database: parameter.bootstrap.initdb.database
					owner:    parameter.bootstrap.initdb.owner
					if parameter.bootstrap.initdb.secret != _|_ {secret: name: parameter.bootstrap.initdb.secret}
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

	errs: [
		if Recovery != _|_ if parameter.backup != _|_ if parameter.backup.objectStore == Recovery.objectStore if *parameter.backup.serverName | context.name == Recovery.cluster {
			"backup would archive into \(Recovery.objectStore)/\(Recovery.cluster), the backups it restores from: give backup a serverName of its own"
		},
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
		bootstrap: *close({initdb: {database: "app", owner: "app"}}) | close({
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
