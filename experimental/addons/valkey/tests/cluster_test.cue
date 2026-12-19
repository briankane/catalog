import "vela/test"

_c: {
	definition: "valkey/v1alpha1/cluster"
	context: {name: "cache", appName: "shop", namespace: "valkey", appNamespace: "valkey"}
}

// Its own namespace's pods, as the isolation policy lets in by default.
_own: {podSelector: {}}

// --- standalone, the default ---

"renders a standalone Valkey 9.2 cache: no volumes, a generated password, its own namespace only": test.#ComponentRender & _c & {
	expect: output: {
		apiVersion: "hyperspike.io/v1"
		kind:       "Valkey"
		metadata: name: "cache"
		spec: {
			image:         "ghcr.io/hyperspike/valkey:9.2.1"
			standalone:    true
			replicas:      0
			anonymousAuth: false
			persistence: mode: "none"
			emptyDir: {}
			networkPolicy: {enabled: true, type: "Kubernetes", clients: [_own] @exact()} @exact()
		} @exact()
	}
}

"version 8.1 runs that minor's image": test.#ComponentRender & _c & {
	parameter: version: "8.1"
	expect: output: spec: image: "ghcr.io/hyperspike/valkey:8.1.4"
}

"refuses a Valkey minor the operator publishes no image for": test.#ComponentRender & _c & {
	parameter: version: "7.2"
	expect: error:      =~"parameter\\.version"
}

"imageRegistry pulls the Valkey image from a mirror": test.#ComponentRender & _c & {
	parameter: imageRegistry: "registry.example.com/mirror"
	expect: output: spec: image: "registry.example.com/mirror/hyperspike/valkey:9.2.1"
}

// --- cluster mode ---

"cluster mode: 3 shards with a replica each, failing over at once for a cache": test.#ComponentRender & _c & {
	parameter: mode: "cluster"
	expect: output: spec: {
		nodes:          3
		replicas:       1
		takeoverPolicy: "Automatic"
		standalone?:    _|_
	}
}

"cluster mode: more shards and replicas": test.#ComponentRender & _c & {
	parameter: {mode: "cluster", shards: 6, replicas: 2}
	expect: output: spec: {nodes: 6, replicas: 2}
}

"refuses a cluster of fewer than 3 shards, which Valkey Cluster can't form": test.#ComponentRender & _c & {
	parameter: {mode: "cluster", shards: 2}
	expect: error: _
}

"refuses more than 5 replicas per shard": test.#ComponentRender & _c & {
	parameter: {mode: "cluster", replicas: 6}
	expect: error: _
}

"cluster mode with persistence waits for an approval before a takeover that can lose writes": test.#ComponentRender & _c & {
	parameter: {mode: "cluster", persistence: "aof", keepVolumes: true}
	expect: output: spec: takeoverPolicy: "Manual"
}

"failover automatic overrides the manual default of a persistent cluster": test.#ComponentRender & _c & {
	parameter: {mode: "cluster", persistence: "rdb", keepVolumes: false, failover: "automatic"}
	expect: output: spec: takeoverPolicy: "Automatic"
}

"failover manual on a cache": test.#ComponentRender & _c & {
	parameter: {mode: "cluster", failover: "manual"}
	expect: output: spec: takeoverPolicy: "Manual"
}

"refuses failover on a standalone server, which has no replicas": test.#ComponentRender & _c & {
	parameter: failover: "manual"
	expect: error:       =~"failover is for cluster mode"
}

// --- persistence ---

"persistence keeps the data on a 1Gi volume per node, deleted with the cluster when keepVolumes is false": test.#ComponentRender & _c & {
	parameter: {persistence: "rdb", keepVolumes: false}
	expect: output: spec: {
		persistence: mode: "rdb"
		emptyDir?: _|_
		storage: spec: {accessModes: ["ReadWriteOnce"], resources: requests: storage: "1Gi"} @exact()
		persistentVolumeClaimRetentionPolicy: {whenDeleted: "Delete", whenScaled: "Delete"} @exact()
	}
}

"keepVolumes true keeps the volumes when the cluster goes": test.#ComponentRender & _c & {
	parameter: {persistence: "aof", keepVolumes: true, storage: {size: "20Gi", class: "fast"}}
	expect: output: spec: {
		persistence: mode: "aof"
		storage: spec: {accessModes: ["ReadWriteOnce"], resources: requests: storage: "20Gi", storageClassName: "fast"} @exact()
		persistentVolumeClaimRetentionPolicy: {whenDeleted: "Retain", whenScaled: "Retain"} @exact()
	}
}

"rdb+aof does both": test.#ComponentRender & _c & {
	parameter: {persistence: "rdb+aof", keepVolumes: true}
	expect: output: spec: persistence: mode: "rdb+aof"
}

"refuses persistence without saying what deleting the cluster does to its volumes": test.#ComponentRender & _c & {
	parameter: persistence: "rdb"
	expect: error:          =~"persistence rdb keeps the data on volumes, so say what deleting the cluster does to them"
}

"refuses keepVolumes on a cache, which has no volumes": test.#ComponentRender & _c & {
	parameter: keepVolumes: true
	expect: error:          =~"keepVolumes is for persistent data"
}

"refuses storage on a cache": test.#ComponentRender & _c & {
	parameter: storage: size: "5Gi"
	expect: error:            =~"storage sizes the data volumes"
}

"refuses a persistence mode the operator doesn't know": test.#ComponentRender & _c & {
	parameter: {persistence: "disk", keepVolumes: true}
	expect: error: _
}

// --- auth ---

"auth names the Secret holding the password, by name and key only": test.#ComponentRender & _c & {
	parameter: auth: {secret: "cache-password", key: "pw"}
	expect: output: spec: servicePassword: {name: "cache-password", key: "pw"} @exact()
}

"auth's key defaults to password": test.#ComponentRender & _c & {
	parameter: auth: secret: "cache-password"
	expect: output: spec: servicePassword: {name: "cache-password", key: "password"} @exact()
}

"no password unless allowAnonymous says so": test.#ComponentRender & _c & {
	parameter: allowAnonymous: true
	expect: output: spec: {anonymousAuth: true, servicePassword?: _|_}
}

"refuses allowAnonymous with a password Secret": test.#ComponentRender & _c & {
	parameter: {allowAnonymous: true, auth: secret: "cache-password"}
	expect: error: =~"allowAnonymous turns the password off"
}

// --- TLS, restore, config, monitoring ---

"tls serves a certificate from a ClusterIssuer by default": test.#ComponentRender & _c & {
	parameter: tls: issuer: name: "internal-ca"
	expect: output: spec: {tls: true, issuerRef: {name: "internal-ca", kind: "ClusterIssuer"} @exact()}
}

"tls from an Issuer in the namespace": test.#ComponentRender & _c & {
	parameter: tls: issuer: {name: "ca", kind: "Issuer"}
	expect: output: spec: issuerRef: {name: "ca", kind: "Issuer"} @exact()
}

"restore loads a backup into the new cluster": test.#ComponentRender & _c & {
	parameter: restore: backup: "cache-1a2b3c4d5e"
	expect: output: spec: restore: {backupName: "cache-1a2b3c4d5e"} @exact()
}

"config is appended to valkey.conf": test.#ComponentRender & _c & {
	parameter: config: "maxmemory 256mb\nmaxmemory-policy allkeys-lru"
	expect: output: spec: extraConfig: "maxmemory 256mb\nmaxmemory-policy allkeys-lru"
}

"monitoring adds the exporter and a ServiceMonitor, letting the monitoring namespace reach it": test.#ComponentRender & _c & {
	parameter: monitoring: true
	expect: output: spec: {
		prometheus:     true
		serviceMonitor: true
		networkPolicy: metrics: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "monitoring"}] @exact()
	}
}

"monitoringNamespace names where Prometheus scrapes from": test.#ComponentRender & _c & {
	parameter: {monitoring: true, monitoringNamespace: "observability"}
	expect: output: spec: networkPolicy: metrics: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "observability"}] @exact()
}

// --- isolation ---

"shareWith lets more namespaces' pods connect": test.#ComponentRender & _c & {
	parameter: shareWith: ["shop", "checkout"]
	expect: output: spec: networkPolicy: clients: [_own, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "shop"}, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "checkout"}] @exact()
}

"isolation false renders no policy, so any pod connects": test.#ComponentRender & _c & {
	parameter: isolation: false
	expect: output: spec: networkPolicy: {enabled: false} @exact()
}

"refuses shareWith with isolation off": test.#ComponentRender & _c & {
	parameter: {isolation: false, shareWith: ["shop"]}
	expect: error: =~"shareWith opens the isolation policy"
}

// --- pods ---

"resources, node selector and tolerations reach each node": test.#ComponentRender & _c & {
	parameter: {
		resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "256Mi"}
		nodeSelector: pool: "data"
		tolerations: [{key: "dedicated", value: "data", effect: "NoSchedule"}]
	}
	expect: output: spec: {
		resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "256Mi"} @exact()
		nodeSelector: {pool: "data"} @exact()
		tolerations: [{key: "dedicated", operator: "Equal", value: "data", effect: "NoSchedule"}] @exact()
	}
}

// --- status ---

_live: {
	_standalone: *true | bool
	_anon:       *false | bool
	_gen:        *2 | int
	apiVersion: "hyperspike.io/v1"
	kind:       "Valkey"
	metadata: {name: "cache", namespace: "valkey", generation: _gen}
	spec: {standalone: _standalone, anonymousAuth: _anon}
	status: {
		observedGeneration: 2
		conditions: [{type: "Ready", status: "True", reason: "Ready", message: "all nodes ready"}, {type: "Degraded", status: "False", reason: "Healthy"}]
	}
}

"healthy when Ready on the current spec, with how to reach it": test.#ComponentStatus & _c & {
	observed: output: _live
	expect: {
		healthy: true
		message: "Ready: cache.valkey.svc:6379"
		details: {host: "cache.valkey.svc", port: "6379", mode: "standalone", secret: "cache", tls: "false"}
	}
}

"the details name the Secret auth set, and cluster mode": test.#ComponentStatus & _c & {
	observed: output: _live & {_standalone: false, spec: {servicePassword: {name: "cache-password", key: "password"}, tls: true}}
	expect: details: {mode: "cluster", secret: "cache-password", tls: "true"}
}

"the details name no Secret without a password": test.#ComponentStatus & _c & {
	observed: output: _live & {_anon: true}
	expect: {
		healthy: true
		message: "Warning: anyone who reaches it connects with no password (allowAnonymous). Ready: cache.valkey.svc:6379"
		details: secret: ""
	}
}

"unhealthy until the operator takes up the spec": test.#ComponentStatus & _c & {
	observed: output: _live & {_gen: 3}
	expect: {healthy: false, message: "Waiting for the operator to take up the spec (generation 3)"}
}

"unhealthy while not Ready, saying why": test.#ComponentStatus & _c & {
	observed: output: {
		metadata: {name: "cache", namespace: "valkey", generation: 1}
		status: {observedGeneration: 1, conditions: [{type: "Ready", status: "False", reason: "Reconciling", message: "1 of 3 nodes ready"}]}
	}
	expect: {healthy: false, message: "Reconciling: 1 of 3 nodes ready"}
}

"unhealthy while the operator reports no Ready condition yet": test.#ComponentStatus & _c & {
	observed: output: {
		metadata: {name: "cache", namespace: "valkey", generation: 1}
		status: {observedGeneration: 1, conditions: [{type: "Progressing", status: "True"}]}
	}
	expect: {healthy: false, message: "Waiting for the operator to report it ready"}
}

"unhealthy before the operator reports anything": test.#ComponentStatus & _c & {
	observed: output: metadata: {name: "cache", namespace: "valkey", generation: 1}
	expect: {healthy: false, message: "Waiting for the operator to deploy it"}
}

"a manual takeover says how to approve it": test.#ComponentStatus & _c & {
	observed: output: {
		metadata: {name: "cache", namespace: "valkey", generation: 1}
		status: {observedGeneration: 1, conditions: [
			{type: "Ready", status: "False", reason: "Degraded"},
			{type: "Degraded", status: "True", reason: "AwaitingManualTakeover", message: "primary of shard 1 restarted empty"},
		]}
	}
	expect: {healthy: false, message: "Waiting for a manual takeover: primary of shard 1 restarted empty. Approve it with kubectl -n valkey annotate valkey cache hyperspike.io/approve-takeover=<node IDs>, or see the failover guide"}
}

