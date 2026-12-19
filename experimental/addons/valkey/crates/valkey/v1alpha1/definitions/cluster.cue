cluster: {
	type:        "component"
	alias:       "Valkey"
	description: "A Valkey server, standalone or a sharded Valkey Cluster, run by valkey-operator: a Service named for the component on port 6379, a password the operator generates or one from a Secret you name, and a NetworkPolicy keeping it to its own namespace. A cache by default, with no volumes; persistence keeps its data on volumes instead."
	attributes: {
		workload: {
			definition: {
				apiVersion: "hyperspike.io/v1"
				kind:       "Valkey"
			}
			type: "valkeys.hyperspike.io"
		}
		status: {
			healthPolicy: #"""
				$o: *context.output | {}
				$gen: *$o.metadata.generation | 0
				$seen: *$o.status.observedGeneration | 0
				$ready: [for c in *$o.status.conditions | [] if c.type == "Ready" if c.status == "True" {c}]
				isHealth: $seen >= $gen && len($ready) > 0
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$gen: *$o.metadata.generation | 0
				$seen: *$o.status.observedGeneration | 0
				$conds: *$o.status.conditions | []
				$ready: [for c in $conds if c.type == "Ready" {c}]
				$name: *$o.metadata.name | ""
				$ns: *$o.metadata.namespace | ""
				$takeover: [for c in $conds if c.type == "Degraded" if c.status == "True" if (*c.reason | "") == "AwaitingManualTakeover" {c}]
				$warn: [if (*$o.spec.anonymousAuth | false) {"Warning: anyone who reaches it connects with no password (allowAnonymous). "}, ""][0]
				message: $warn + [
					if len($takeover) > 0 {"Waiting for a manual takeover: \(*$takeover[0].message | "a primary came back without its data"). Approve it with kubectl -n \($ns) annotate valkey \($name) hyperspike.io/approve-takeover=<node IDs>, or see the failover guide"},
					if $o.status == _|_ {"Waiting for the operator to deploy it"},
					if $seen < $gen {"Waiting for the operator to take up the spec (generation \($gen))"},
					if len($ready) > 0 if $ready[0].status == "True" {"Ready: \($name).\($ns).svc:6379"},
					if len($ready) > 0 {"\(*$ready[0].reason | "NotReady"): \(*$ready[0].message | "waiting for the operator")"},
					"Waiting for the operator to report it ready",
				][0]
				"""#
			details: #"""
				$o: *context.output | {}
				$anon: *$o.spec.anonymousAuth | false
				$name: *$o.metadata.name | ""
				host: "\($name).\(*$o.metadata.namespace | "").svc"
				port: 6379
				mode: [if (*$o.spec.standalone | false) {"standalone"}, "cluster"][0]
				secret: [if $anon {""}, if $o.spec.servicePassword.name != _|_ {$o.spec.servicePassword.name}, $name][0]
				tls: *$o.spec.tls | false
				"""#
		}
	}
}

template: {
	// The image of each Valkey minor, as valkey-operator publishes it.
	let Images = {"9.2": "hyperspike/valkey:9.2.1", "8.1": "hyperspike/valkey:8.1.4"}
	let Registry = [if parameter.imageRegistry != _|_ {"\(parameter.imageRegistry)/"}, "ghcr.io/"][0]
	let Cluster = parameter.mode == "cluster"
	let Persistent = parameter.persistence != "none"
	let Failover = [if parameter.failover != _|_ {parameter.failover}, if Persistent {"manual"}, "automatic"][0]
	let Storage = [if parameter.storage != _|_ {parameter.storage}, {size: "1Gi"}][0]
	let Keep = [if parameter.keepVolumes != _|_ if parameter.keepVolumes {"Retain"}, "Delete"][0]

	output: {
		apiVersion: "hyperspike.io/v1"
		kind:       "Valkey"
		metadata: name: context.name
		spec: {
			image: "\(Registry)\(Images[parameter.version])"
			if !Cluster {
				standalone: true
				replicas:   0
			}
			if Cluster {
				nodes:          parameter.shards
				replicas:       parameter.replicas
				takeoverPolicy: [if Failover == "manual" {"Manual"}, "Automatic"][0]
			}
			anonymousAuth: parameter.allowAnonymous
			if parameter.auth != _|_ {servicePassword: {name: parameter.auth.secret, key: parameter.auth.key}}
			if parameter.tls != _|_ {
				tls: true
				issuerRef: {name: parameter.tls.issuer.name, kind: parameter.tls.issuer.kind}
			}
			persistence: mode: parameter.persistence
			if !Persistent {emptyDir: {}}
			if Persistent {
				storage: spec: {
					accessModes: ["ReadWriteOnce"]
					resources: requests: storage: Storage.size
					if Storage.class != _|_ {storageClassName: Storage.class}
				}
				persistentVolumeClaimRetentionPolicy: {whenDeleted: Keep, whenScaled: Keep}
			}
			if parameter.restore != _|_ {restore: backupName: parameter.restore.backup}
			networkPolicy: {
				enabled: parameter.isolation
				if parameter.isolation {
					type: "Kubernetes"
					// Its own namespace's pods, and those of each namespace it is shared with.
					clients: [{podSelector: {}}, if parameter.shareWith != _|_ for n in parameter.shareWith {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": n}]
					if parameter.monitoring {metrics: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.monitoringNamespace}]}
				}
			}
			if parameter.monitoring {
				prometheus:     true
				serviceMonitor: true
			}
			if parameter.config != _|_ {extraConfig: parameter.config}
			if parameter.resources != _|_ {resources: parameter.resources}
			if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
			if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
		}
	}

	errs: [
		if parameter.auth != _|_ if parameter.allowAnonymous {"allowAnonymous turns the password off, so auth would set one nobody is asked for: leave one of them out"},
		if Persistent if parameter.keepVolumes == _|_ {"persistence \(parameter.persistence) keeps the data on volumes, so say what deleting the cluster does to them: keepVolumes true keeps them, false deletes them with it"},
		if !Persistent if parameter.keepVolumes != _|_ {"keepVolumes is for persistent data, and with persistence none there are no volumes: set persistence rdb or aof, or leave keepVolumes out"},
		if !Persistent if parameter.storage != _|_ {"storage sizes the data volumes, and with persistence none there are none: set persistence rdb or aof, or leave storage out"},
		if !Cluster if parameter.failover != _|_ {"failover is for cluster mode, whose replicas take over from a lost primary: a standalone server has none"},
		if !parameter.isolation if parameter.shareWith != _|_ {"shareWith opens the isolation policy to more namespaces, and with isolation off every namespace reaches it already: leave shareWith out, or turn isolation on"},
	]

	parameter: {
		// +usage=standalone runs one server, with cluster mode off, for any client. cluster runs a sharded Valkey Cluster, which needs a client that speaks the cluster protocol. Can't be changed once made
		// +ui:label=Mode
		// +ui:optionLabel=standalone:Standalone server
		// +ui:optionLabel=cluster:Sharded cluster
		mode: *"standalone" | "cluster"
		// +usage=Shards of the cluster, each a primary owning a share of the keys, 3 or more. Default: 3
		// +ui:label=Shards
		// +ui:showWhen=mode == "cluster"
		shards: *3 | int & >=3
		// +usage=Replicas of each shard's primary, which take over when it is lost. Default: 1
		// +ui:label=Replicas
		// +ui:showWhen=mode == "cluster"
		replicas: *1 | int & >=0 & <=5
		// +usage=Valkey minor to run, from valkey-operator's own images. Move up a minor at a time: an older Valkey can't load what a newer one saved
		// +ui:label=Valkey Version
		version: *"9.2" | "8.1"
		// +usage=What Valkey keeps on disk. none is a cache: no volumes, and a restarted node comes back empty. rdb takes snapshots, aof logs every write, rdb+aof does both. Can't be switched between none and the others once made, as the data moves from memory to volumes
		// +ui:label=Persistence
		// +ui:optionLabel=none:None (a cache)
		// +ui:optionLabel=rdb:Snapshots (RDB)
		// +ui:optionLabel=aof:Every write (AOF)
		// +ui:optionLabel=rdb+aof:Both
		persistence: *"none" | "rdb" | "aof" | "rdb+aof"
		// +usage=The volume each node keeps its data on, with persistence
		// +ui:label=Storage
		// +ui:showWhen=persistence != "none"
		storage?: {
			// +usage=Size of each node's volume. Default: 1Gi
			// +ui:label=Size
			// +ui:type=Memory
			size: *"1Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass of the volumes. Default: the cluster's default class
			// +ui:label=Storage Class
			class?: string
		}
		// +usage=What deleting the cluster does to its volumes, with persistence: true keeps them, and the data on them, for a cluster of the same name to take up; false deletes them. Required with persistence, so a delete is never a surprise
		// +ui:label=Keep Volumes
		// +ui:showWhen=persistence != "none"
		keepVolumes?: bool
		// +usage=Who promotes a replica when a primary comes back without its data, in cluster mode. automatic promotes the one with the most data at once; manual waits until someone approves, as an automatic promotion can lose the writes the lost primary had acknowledged. Default: manual with persistence, automatic for a cache
		// +ui:label=Failover
		// +ui:showWhen=mode == "cluster"
		failover?: "automatic" | "manual"
		// +usage=The Secret holding the password clients use, in the Application's namespace. Default: the operator generates one into a Secret named for the component, key password
		// +ui:label=Password Secret
		auth?: {
			// +usage=Name of the Secret
			// +ui:label=Secret
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Key of the password in it. Default: password
			// +ui:label=Key
			key: *"password" | string
		}
		// +usage=Let clients connect with no password at all. Anyone who can reach the Service can then read and write every key, so only for a cache on a network you trust
		// +ui:label=Allow Anonymous
		allowAnonymous: *false | bool
		// +usage=Serve TLS, with a certificate from cert-manager
		// +ui:label=TLS
		// +ui:requiresAddon=cert-manager
		tls?: {
			// +usage=The cert-manager issuer that signs the server's certificate
			// +ui:label=Issuer
			issuer: {
				// +usage=Name of the issuer
				// +ui:label=Name
				name: string
				// +usage=ClusterIssuer, or an Issuer in the Application's namespace
				// +ui:label=Kind
				kind: *"ClusterIssuer" | "Issuer"
			}
		}
		// +usage=Load a Completed backup, a ValkeyBackup in the Application's namespace, into the new cluster before it starts. It needs as many shards as the backup: 1 for a standalone server. Set when the cluster is made, never later
		// +ui:advanced
		// +ui:label=Restore
		restore?: {
			// +usage=Name of the ValkeyBackup, such as the one the backup step reports
			// +ui:label=Backup
			backup: string
		}
		// +usage=A NetworkPolicy letting in only the Application's own namespace, the namespaces in shareWith and the operator; off, any pod in the cluster can connect
		// +ui:label=Isolation
		isolation: *true | bool
		// +usage=More namespaces whose pods may connect, through the isolation policy
		// +ui:label=Share With
		// +ui:showWhen=isolation
		shareWith?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
		// +usage=Metrics from an exporter beside each node, and a ServiceMonitor for the prometheus addon's Prometheus. Needs the Prometheus operator's CRDs
		// +ui:label=Monitoring
		// +ui:requiresAddon=prometheus
		monitoring: *false | bool
		// +usage=The namespace Prometheus scrapes from, which the isolation policy lets reach the exporter. Default: monitoring, the prometheus addon's
		// +ui:advanced
		// +ui:label=Monitoring Namespace
		// +ui:showWhen=monitoring
		monitoringNamespace: *"monitoring" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Lines appended to valkey.conf, such as maxmemory 256mb and maxmemory-policy allkeys-lru. Leave the port, dir, cluster and tls settings to the operator
		// +ui:advanced
		// +ui:label=Config
		// +ui:type=TextArea
		config?: string
		// +usage=Registry to pull the Valkey image from in place of ghcr.io, such as a mirror's registry.example.com
		// +ui:advanced
		// +ui:label=Image Registry
		// +ui:placeholder=registry.example.com
		imageRegistry?: =~"^[^/\\s]+(/[^/\\s]+)*$"
		// +usage=CPU and memory for each Valkey node
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Resources
		resources?: {
			// +usage=What it is guaranteed
			// +ui:label=Requests
			requests?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:placeholder=100m
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:placeholder=128Mi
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
				// +ui:placeholder=256Mi
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=Run the nodes only on nodes with these labels
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the nodes tolerate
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
