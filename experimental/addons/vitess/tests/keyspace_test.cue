import "vela/test"

// _t adds a keyspace to a cluster with two cells, an amd64 affinity and an external etcd's client certificate.
_t: {
	definition: "vitess/v1alpha1/keyspace"
	context: {name: "orders", appName: "orders", namespace: "vitess", componentType: "vitess-v1alpha1-cluster"}
	workload: {
		apiVersion: "planetscale.com/v2"
		kind:       "VitessCluster"
		metadata: {name: "orders", annotations: _annotations}
		spec: {
			cells: [{name: "zone1"}, {name: "zone2"}]
			vitessDashboard: {
				extraFlags: {"security-policy": "read-only", "topo-etcd-tls-ca": "/vt/topo-tls/ca.crt"}
				affinity: nodeAffinity: {}
				extraVolumes: [{name: "topo-tls", secret: secretName: "orders-etcd-client"}]
				extraVolumeMounts: [{name: "topo-tls", mountPath: "/vt/topo-tls", readOnly: true}]
			}
			keyspaces: [{name: "commerce"}]
		}
	}
	_annotations: *{} | {...}
}

"adds a keyspace beside the cluster's own, on the cluster's cells, placement and lockserver": test.#TraitRender & _t & {
	parameter: {name: "customer", shards: 2, storage: size: "20Gi"}
	expect: output: spec: keyspaces: [{name: "commerce"}, {
		name:             "customer"
		durabilityPolicy: "semi_sync"
		turndownPolicy:   "RequireIdle"
		vitessOrchestrator: {
			extraFlags: {"topo-etcd-tls-ca": "/vt/topo-tls/ca.crt"} @exact()
			affinity: nodeAffinity: {}
			extraVolumes: [_]
			extraVolumeMounts: [_]
		}
		partitionings: [{equal: {parts: 2, shardTemplate: {
			databaseInitScriptSecret: {name: "orders-init-db", key: "init_db.sql"}
			tabletPools: [
				{cell: "zone1", type: "replica", replicas: 2, vttablet: extraFlags: {"db-charset": "utf8mb4", "topo-etcd-tls-ca": "/vt/topo-tls/ca.crt"} @exact(), dataVolumeClaimTemplate: resources: requests: storage: "20Gi", affinity: nodeAffinity: {}, extraVolumes: [_]},
				{cell: "zone2", type: "replica", replicas: 2},
			] @exact()
		}}}] @exact()
	}] @exact()
}

"follows the cluster's MySQL 8.4 preparation and monitoring": test.#TraitRender & _t & {
	_annotations: {"vitess.oam.dev/mysql-84-prepared": "true", "vitess.oam.dev/monitoring": "true"}
	parameter: name: "customer"
	expect: output: spec: keyspaces: [_, {partitionings: [{equal: shardTemplate: tabletPools: [{mysqld: configOverrides: "innodb_fast_shutdown=0", mysqldExporter: resources: _}, _]}]}]
}

"refuses a keyspace the cluster component already lists, rather than merging two settings": test.#TraitRender & _t & {
	parameter: name: "commerce"
	expect: error: =~"keyspace commerce is in the cluster component's keyspaces already: set it in one place"
}

"refuses semi_sync with one replica, as the component does": test.#TraitRender & _t & {
	parameter: {name: "customer", tablets: replicas: 1}
	expect: error: =~"keyspace customer is semi_sync with 1 replica tablet"
}

"refuses a reserved name": test.#TraitRender & _t & {
	parameter: name: "_vt"
	expect: error: _
}

"adds a keyspace to a rendered cluster component": test.#ComponentRender & {
	definition: "vitess/v1alpha1/cluster"
	context: {name: "orders", appName: "orders", namespace: "vitess", appNamespace: "vitess"}
	parameter: {version: "24", users: secret: "orders-users", keyspaces: [{name: "commerce"}]}
	traits: [{definition: "vitess/v1alpha1/keyspace", parameter: {name: "customer", shards: 2}}]
	expect: output: spec: keyspaces: [{name: "commerce"}, {name: "customer", partitionings: [{equal: parts: 2}]}] @exact()
}

"refuses a keyspace on a rendered cluster component that lists it": test.#ComponentRender & {
	definition: "vitess/v1alpha1/cluster"
	context: {name: "orders", appName: "orders", namespace: "vitess", appNamespace: "vitess"}
	parameter: {version: "24", users: secret: "orders-users", keyspaces: [{name: "commerce"}]}
	traits: [{definition: "vitess/v1alpha1/keyspace", parameter: name: "commerce"}]
	expect: error: =~"keyspace commerce is in the cluster component's keyspaces already"
}
