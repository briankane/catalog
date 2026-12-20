import "vela/test"

// _c is a cluster on Vitess 24 with its users Secret and no keyspace; _k adds one; _bare has neither version nor users.
_bare: {
	definition: "vitess/v1alpha1/cluster"
	context: {name: "orders", appName: "orders", namespace: "vitess", appNamespace: "vitess"}
}
_c: _bare & {parameter: {version: *"24" | string, users: secret: "orders-users"}}
_k: _c & {parameter: keyspaces: [{name: "commerce"}]}

// The tablet pool a default keyspace gets in cell zone1.
_pool: {
	cell:     "zone1"
	type:     "replica"
	replicas: 2
	vttablet: {
		extraFlags: {"db-charset": "utf8mb4"} @exact()
		resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "256Mi"} @exact()
	}
	mysqld: {resources: {requests: {cpu: "100m", memory: "512Mi"}, limits: memory: "1Gi"}} @exact()
	dataVolumeClaimTemplate: {accessModes: ["ReadWriteOnce"], resources: requests: storage: "10Gi"} @exact()
	mysqldExporter?: _|_
}

// --- the VitessCluster ---

"renders a cluster on Vitess 24 and MySQL 8.4, one cell, its users Secret on vtgate, protected from deletion": test.#ComponentRender & _k & {
	expect: output: {
		apiVersion: "planetscale.com/v2"
		kind:       "VitessCluster"
		metadata: {
			name: "orders"
			labels: "vitess.oam.dev/deletion-protection": "true"
			annotations: {"vitess.oam.dev/mysql-84-prepared"?: _|_, "vitess.oam.dev/passwordless"?: _|_, "vitess.oam.dev/monitoring"?: _|_}
		}
		spec: {
			images: {
				vtctld:   "vitess/lite:v24.0.6"
				vtgate:   "vitess/lite:v24.0.6"
				vttablet: "vitess/lite:v24.0.6"
				vtbackup: "vitess/lite:v24.0.6"
				vtorc:    "vitess/lite:v24.0.6"
				vtadmin:  "vitess/vtadmin:v24.0.6"
				mysqld: {mysql80Compatible: "vitess/lite:v24.0.6-mysql84"} @exact()
				mysqldExporter: "prom/mysqld-exporter:v0.18.0"
			} @exact()
			updateStrategy: {type: "Immediate"} @exact()
			globalLockserver: {etcd: {resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "256Mi"}} @exact()} @exact()
			cells: [{
				name: "zone1"
				gateway: {
					replicas: 1
					authentication: static: {
						secret: {name: "orders-users", key: "users.json"} @exact()
					}
					resources:        _
					extraFlags?:      _|_
					secureTransport?: _|_
				} @exact()
			}] @exact()
			vitessDashboard: {
				cells: ["zone1"]
				extraFlags: {"security-policy": "read-only"} @exact()
				replicas:  1
				resources: _
			} @exact()
			keyspaces: [{
				name:               "commerce"
				durabilityPolicy:   "semi_sync"
				turndownPolicy:     "RequireIdle"
				vitessOrchestrator: _
				partitionings: [{equal: {parts: 1, shardTemplate: {
					databaseInitScriptSecret: {name: "orders-init-db", key: "init_db.sql"} @exact()
					tabletPools: [_pool] @exact()
				}}}] @exact()
			}] @exact()
			backup?:           _|_
			vtadmin?:          _|_
			imagePullSecrets?: _|_
		} @exact()
	}
}

"runs Vitess 23 on its own images, with the mysqld-exporter operator 2.16 can configure": test.#ComponentRender & _c & {
	parameter: version: "23"
	expect: output: spec: images: {vtgate: "vitess/lite:v23.0.9", vtadmin: "vitess/vtadmin:v23.0.9", mysqld: mysql80Compatible: "vitess/lite:v23.0.9-mysql84", mysqldExporter: "prom/mysqld-exporter:v0.14.0"}
}

"runs MySQL 8.0 on its image, for a cluster from before 8.4": test.#ComponentRender & _c & {
	parameter: mysql: "8.0"
	expect: output: spec: images: mysqld: mysql80Compatible: "vitess/lite:v24.0.6-mysql80"
}

"needs a Vitess major, so an addon upgrade never picks one": test.#ComponentRender & _bare & {
	parameter: users: secret: "orders-users"
	expect: error:      _
}

"refuses a Vitess major the crate's line doesn't run": test.#ComponentRender & _c & {
	parameter: version: "25"
	expect: error:      _
}

"prepares MySQL 8.0 for 8.4: a clean shutdown on every tablet, and the annotation the addon's policy reads": test.#ComponentRender & _k & {
	parameter: {mysql: "8.0", prepareMySQL84: true}
	expect: output: {
		metadata: {
			annotations: {"vitess.oam.dev/mysql-84-prepared": "true"} @exact()
		}
		spec: {
			images: mysqld: mysql80Compatible: "vitess/lite:v24.0.6-mysql80"
			keyspaces: [{partitionings: [{equal: shardTemplate: tabletPools: [{mysqld: configOverrides: "innodb_fast_shutdown=0"}]}]}]
		}
	}
}

"prepareMySQL84 on 8.4 already changes nothing": test.#ComponentRender & _k & {
	parameter: prepareMySQL84: true
	expect: output: {
		metadata: annotations: "vitess.oam.dev/mysql-84-prepared"?: _|_
		spec: keyspaces: [{partitionings: [{equal: shardTemplate: tabletPools: [{mysqld: configOverrides?: _|_}]}]}]
	}
}

"pulls every image from a mirror, the etcd image too": test.#ComponentRender & _c & {
	parameter: {imageRegistry: "registry.example.com/mirror/", imagePullSecrets: ["mirror"]}
	expect: output: spec: {
		images: {vtgate: "registry.example.com/mirror/vitess/lite:v24.0.6", vtadmin: "registry.example.com/mirror/vitess/vtadmin:v24.0.6", mysqldExporter: "registry.example.com/mirror/prom/mysqld-exporter:v0.18.0"}
		globalLockserver: etcd: image: "registry.example.com/mirror/coreos/etcd:v3.5.17"
		imagePullSecrets: [{name: "mirror"}] @exact()
	}
}

"turning deletion protection off is a label the addon's policy reads": test.#ComponentRender & _c & {
	parameter: deletionProtection: false
	expect: output: metadata: labels: "vitess.oam.dev/deletion-protection": "false"
}

// --- keyspaces ---

"shards a keyspace evenly, with rdonly tablets in every cell": test.#ComponentRender & _c & {
	parameter: {
		cells: [{name: "zone1", zone: "eu-west-1a"}, {name: "zone2"}]
		keyspaces: [{name: "customer", shards: 2, tablets: {replicas: 3, rdonly: 1}, storage: {size: "50Gi", class: "gp3"}, databaseName: "customers"}]
	}
	expect: output: spec: {
		cells: [{name: "zone1", zone: "eu-west-1a"}, {name: "zone2", zone?: _|_}]
		vitessDashboard: cells: ["zone1", "zone2"]
		keyspaces: [{
			databaseName: "customers"
			partitionings: [{equal: {parts: 2, shardTemplate: {
				tabletPools: [
					{cell: "zone1", type: "replica", replicas: 3, dataVolumeClaimTemplate: {resources: requests: storage: "50Gi", storageClassName: "gp3"}},
					{cell: "zone2", type: "replica", replicas: 3},
					{cell: "zone1", type: "rdonly", replicas: 1},
					{cell: "zone2", type: "rdonly", replicas: 1},
				] @exact()
			}}}] @exact()
		}]
	}
}

"reshards by adding the new partitioning beside the old one": test.#ComponentRender & _c & {
	parameter: keyspaces: [{name: "customer", shards: 1, reshardTo: 2}]
	expect: output: spec: keyspaces: [{partitionings: [{equal: parts: 1}, {equal: parts: 2}] @exact()}]
}

"sizes a keyspace's vttablet and mysqld": test.#ComponentRender & _c & {
	parameter: keyspaces: [{name: "commerce", resources: {vttablet: limits: memory: "1Gi", mysqld: {requests: {cpu: "1", memory: "4Gi"}, limits: memory: "4Gi"}}}]
	expect: output: spec: keyspaces: [{partitionings: [{equal: shardTemplate: tabletPools: [{
		vttablet: {
			resources: {limits: memory: "1Gi"} @exact()
		}
		mysqld: {
			resources: {requests: {cpu: "1", memory: "4Gi"}, limits: memory: "4Gi"} @exact()
		}
	}]}]}]
}

"refuses semi_sync with one replica, which would stall every write": test.#ComponentRender & _c & {
	parameter: keyspaces: [{name: "commerce", tablets: replicas: 1}]
	expect: error: =~"keyspace commerce is semi_sync with 1 replica tablet: the primary needs a replica to acknowledge each write"
}

"takes one replica with durability none": test.#ComponentRender & _c & {
	parameter: keyspaces: [{name: "commerce", tablets: replicas: 1, durability: "none"}]
	expect: output: spec: keyspaces: [{durabilityPolicy: "none"}]
}

"refuses resharding to the shard count it has": test.#ComponentRender & _c & {
	parameter: keyspaces: [{name: "commerce", shards: 2, reshardTo: 2}]
	expect: error: =~"keyspace commerce reshards to 2 shards, which it has"
}

"refuses a keyspace listed twice": test.#ComponentRender & _c & {
	parameter: keyspaces: [{name: "commerce"}, {name: "commerce"}]
	expect: error: =~"keyspace commerce is listed twice"
}

"refuses a keyspace name Vitess keeps for itself": test.#ComponentRender & _c & {
	parameter: keyspaces: [{name: "vt_commerce"}]
	expect: error: =~"keyspace vt_commerce takes a name Vitess keeps for itself"
}

"refuses an empty cell list": test.#ComponentRender & _c & {
	parameter: cells: []
	expect: error: _
}

// --- users ---

"refuses a cluster with no users Secret, as vtgate would let anyone in": test.#ComponentRender & _bare & {
	parameter: version: "24"
	expect: error:    =~"users names the Secret holding vtgate's users.json; leave it out only with allowPasswordless"
}

"lets anyone in only with allowPasswordless, and says so on the cluster": test.#ComponentRender & _bare & {
	parameter: {version: "24", allowPasswordless: true, keyspaces: [{name: "commerce"}]}
	expect: output: {
		metadata: {
			annotations: {"vitess.oam.dev/passwordless": "true"} @exact()
		}
		spec: cells: [{gateway: {
			extraFlags: {"mysql-auth-server-impl": "none"} @exact()
			authentication?: _|_
		}}]
	}
}

"refuses users and allowPasswordless together": test.#ComponentRender & _c & {
	parameter: allowPasswordless: true
	expect: error:                =~"users and allowPasswordless are set together"
}

"reads users.json from another key": test.#ComponentRender & _c & {
	parameter: users: {secret: "orders-users", key: "vtgate.json"}
	expect: output: spec: cells: [{gateway: authentication: static: secret: {name: "orders-users", key: "vtgate.json"}}]
}

// --- TLS ---

"has cert-manager make vtgate's certificate, and requires TLS": test.#ComponentRender & _c & {
	parameter: {tls: issuer: name: "platform-ca", requireTLS: true}
	expect: {
		output: spec: cells: [{gateway: {
			secureTransport: {
				required: true
				tls: {certSecret: {name: "orders-vtgate-tls", key: "tls.crt"}, keySecret: {name: "orders-vtgate-tls", key: "tls.key"}} @exact()
			} @exact()
		}}]
		outputs: certificate: {
			apiVersion: "cert-manager.io/v1"
			kind:       "Certificate"
			metadata: name: "orders-vtgate-tls"
			spec: {
				secretName: "orders-vtgate-tls"
				issuerRef: {name: "platform-ca", kind: "ClusterIssuer"} @exact()
				dnsNames: ["orders", "orders.vitess", "orders.vitess.svc", "orders.vitess.svc.cluster.local"] @exact()
			} @exact()
		}
	}
}

"serves TLS from a Secret of the user's, and makes no Certificate": test.#ComponentRender & _c & {
	parameter: tls: secret: name: "orders-tls"
	expect: {
		output: spec: cells: [{gateway: secureTransport: {required: false, tls: certSecret: name: "orders-tls"}}]
		outputs: certificate?: _|_
	}
}

"refuses requireTLS with no certificate": test.#ComponentRender & _c & {
	parameter: requireTLS: true
	expect: error:         =~"requireTLS needs tls"
}

"refuses an issuer and a secret together": test.#ComponentRender & _c & {
	parameter: tls: {issuer: name: "platform-ca", secret: name: "orders-tls"}
	expect: error: _
}

// --- the Service, NetworkPolicies and init script ---

"puts a stable Service, named for the component, in front of vtgate": test.#ComponentRender & _c & {
	expect: outputs: service: {
		apiVersion: "v1"
		kind:       "Service"
		metadata: name: "orders"
		spec: {
			selector: {"planetscale.com/cluster": "orders", "planetscale.com/component": "vtgate"} @exact()
			ports: [{name: "mysql", port: 3306, targetPort: 3306, protocol: "TCP"}] @exact()
		} @exact()
	}
}

"ships upstream's init script, which sets no password": test.#ComponentRender & _c & {
	expect: outputs: "init-db": {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: name:            "orders-init-db"
		stringData: "init_db.sql": =~"CREATE USER 'vt_dba'@'localhost';" & !~"(?i)identified|password" & !~"custom_sql"
	}
}

"keeps the cluster's internals to its own pods, the crate's steps and the operator": test.#ComponentRender & _c & {
	expect: outputs: "network-policy-internal": {
		spec: {
			podSelector: {
				matchLabels: {"planetscale.com/cluster": "orders"} @exact()
				matchExpressions: [{key: "planetscale.com/component", operator: "NotIn", values: ["vtgate"]}] @exact()
			} @exact()
			policyTypes: ["Ingress"]
			ingress: [{from: [
				{podSelector: {
					matchLabels: {"planetscale.com/cluster": "orders"} @exact()
				}},
				{podSelector: {
					matchLabels: {"vitess.oam.dev/step": "orders"} @exact()
				}},
				{namespaceSelector: {
					matchLabels: {"kubernetes.io/metadata.name": "vitess-system"} @exact()
				}},
			] @exact()
			}] @exact()
		} @exact()
	}
}

"opens vtgate's MySQL port to the namespace and to the clients named, and nothing else": test.#ComponentRender & _c & {
	parameter: isolation: clients: [{namespaces: "kubernetes.io/metadata.name": "shop"}, {namespaces: team: "data", pods: app: "etl"}]
	expect: outputs: "network-policy-vtgate": spec: {
		podSelector: {
			matchLabels: {"planetscale.com/cluster": "orders", "planetscale.com/component": "vtgate"} @exact()
		}
		ingress: [{from: [_, _, _] @exact(), ports?: _|_}, {
			ports: [{port: 3306, protocol: "TCP"}] @exact()
			from: [
				{podSelector: {} @exact()},
				{namespaceSelector: {
					matchLabels: {"kubernetes.io/metadata.name": "shop"} @exact()
				}, podSelector?: _|_
				},
				{namespaceSelector: {
					matchLabels: {team: "data"} @exact()
				}, podSelector: {
					matchLabels: {app: "etl"} @exact()
				}},
			] @exact()
		}] @exact()
	}
}

"renders no NetworkPolicy with isolation off": test.#ComponentRender & _c & {
	parameter: isolation: enabled: false
	expect: outputs: {"network-policy-internal"?: _|_, "network-policy-vtgate"?: _|_}
}

// --- backups ---

"refuses an S3 endpoint with no scheme, which Vitess's S3 client can't resolve": test.#ComponentRender & _c & {
	parameter: backup: location: s3: {bucket: "vitess-backups", endpoint: "seaweedfs-s3.storage.svc:8333", credentials: secret: "orders-s3"}
	expect: error: _
}

"backs up to S3 by a credentials Secret, under an account of the cluster's own": test.#ComponentRender & _c & {
	parameter: backup: location: s3: {bucket: "vitess-backups", endpoint: "http://seaweedfs-s3.storage.svc:8333", pathStyle: true, prefix: "orders", credentials: secret: "orders-s3"}
	expect: {
		output: spec: {
			backup: {
				engine: "builtin"
				subcontroller: {serviceAccountName: "orders-vitess-backup"} @exact()
				locations: [{s3: {
					bucket:         "vitess-backups"
					region:         "us-east-1"
					endpoint:       "http://seaweedfs-s3.storage.svc:8333"
					forcePathStyle: true
					keyPrefix:      "orders"
					authSecret: {name: "orders-s3", key: "credentials"} @exact()
				} @exact()
				}] @exact()
				schedules?: _|_
			} @exact()
		}
		outputs: {
			"backup-account": {kind: "ServiceAccount", metadata: name: "orders-vitess-backup"}
			"backup-role": {kind: "Role", rules: [{apiGroups: ["planetscale.com"]}, {apiGroups: [""], resources: ["events"], verbs: ["create", "patch"] @exact()}] @exact()}
			"backup-binding": {
				roleRef: {kind: "Role", name: "orders-vitess-backup"}
				subjects: [{kind: "ServiceAccount", name: "orders-vitess-backup", namespace: "vitess"}] @exact()
			}
		}
	}
}

"backs up to a volume claim": test.#ComponentRender & _c & {
	parameter: backup: {location: volume: claim: "orders-backups", engine: "xtrabackup"}
	expect: output: spec: backup: {engine: "xtrabackup", locations: [{volume: {persistentVolumeClaim: {claimName: "orders-backups"} @exact()} @exact()}] @exact()}
}

"renders no backup account without backups": test.#ComponentRender & _c & {
	expect: outputs: {"backup-account"?: _|_, "backup-role"?: _|_, "backup-binding"?: _|_}
}

"schedules a nightly backup of every keyspace and a frequent one of one keyspace": test.#ComponentRender & _c & {
	parameter: backup: {
		location: volume: claim: "orders-backups"
		schedules: [{name: "nightly", schedule: "0 2 * * *"}, {name: "orders", frequency: "6h", keyspace: "commerce", method: "vtbackup"}]
	}
	expect: output: spec: backup: schedules: [{
		name:         "nightly"
		schedule:     "0 2 * * *"
		backupMethod: "vtctldclient"
		strategies: [{name: "all", scope: "Cluster", keyspace?: _|_}] @exact()
		frequency?: _|_
	}, {
		name:         "orders"
		frequency:    "6h"
		backupMethod: "vtbackup"
		strategies: [{name: "commerce", scope: "Keyspace", keyspace: "commerce"}] @exact()
		schedule?: _|_
	}]
}

"refuses backup schedules on Vitess 23, whose operator has no schedule scope": test.#ComponentRender & _c & {
	parameter: {version: "23", backup: {location: volume: claim: "b", schedules: [{name: "nightly", schedule: "0 2 * * *"}]}}
	expect: error: =~"backup schedules need Vitess 24 and operator 2.17"
}

"refuses a schedule with both a schedule and a frequency": test.#ComponentRender & _c & {
	parameter: backup: {location: volume: claim: "b", schedules: [{name: "nightly", schedule: "0 2 * * *", frequency: "6h"}]}
	expect: error: =~"backup schedule nightly takes a schedule or a frequency, one of them"
}

"refuses a schedule with neither": test.#ComponentRender & _c & {
	parameter: backup: {location: volume: claim: "b", schedules: [{name: "nightly"}]}
	expect: error: =~"backup schedule nightly takes a schedule or a frequency"
}

// --- the lockserver ---

"uses an external etcd with its client certificate, mounted into every Vitess pod": test.#ComponentRender & _k & {
	parameter: externalLockserver: {address: "etcd.platform.svc:2379", rootPath: "/vitess/orders", tls: secret: "orders-etcd-client"}
	expect: output: spec: {
		globalLockserver: {external: {implementation: "etcd2", address: "etcd.platform.svc:2379", rootPath: "/vitess/orders"} @exact()} @exact()
		cells: [{gateway: {
			extraFlags: {"topo-etcd-tls-ca": "/vt/topo-tls/ca.crt", "topo-etcd-tls-cert": "/vt/topo-tls/tls.crt", "topo-etcd-tls-key": "/vt/topo-tls/tls.key"} @exact()
			extraVolumes: [{name: "topo-tls", secret: secretName: "orders-etcd-client"}] @exact()
			extraVolumeMounts: [{name: "topo-tls", mountPath: "/vt/topo-tls", readOnly: true}] @exact()
		}}]
		vitessDashboard: {
			extraFlags: {"security-policy": "read-only", "topo-etcd-tls-ca": _, "topo-etcd-tls-cert": _, "topo-etcd-tls-key": _} @exact()
		}
		keyspaces: [{
			vitessOrchestrator: {extraFlags: {"topo-etcd-tls-ca": _, "topo-etcd-tls-cert": _, "topo-etcd-tls-key": _} @exact(), extraVolumes: [_]}
			partitionings: [{equal: shardTemplate: tabletPools: [{vttablet: {
				extraFlags: {"db-charset": "utf8mb4", "topo-etcd-tls-ca": _, "topo-etcd-tls-cert": _, "topo-etcd-tls-key": _} @exact()
			}, extraVolumes: [_]}]}]
		}]
	}
}

"refuses an external lockserver with no certificate, unless the network is trusted": test.#ComponentRender & _c & {
	parameter: externalLockserver: {address: "etcd.platform.svc:2379", rootPath: "/vitess/orders"}
	expect: error: =~"externalLockserver has no tls"
}

"takes an external lockserver on a trusted network with allowInsecure": test.#ComponentRender & _c & {
	parameter: externalLockserver: {address: "etcd.platform.svc:2379", rootPath: "/vitess/orders", allowInsecure: true}
	expect: output: spec: {globalLockserver: external: address: "etcd.platform.svc:2379", cells: [{gateway: extraFlags?: _|_}]}
}

"refuses a root path that isn't absolute": test.#ComponentRender & _c & {
	parameter: externalLockserver: {address: "etcd.platform.svc:2379", rootPath: "vitess", allowInsecure: true}
	expect: error: _
}

// --- VTAdmin, monitoring and placement ---

"runs VTAdmin with its RBAC file": test.#ComponentRender & _c & {
	parameter: vtadmin: rbac: secret: "orders-vtadmin-rbac"
	expect: output: spec: vtadmin: {
		cells: ["zone1"]
		rbac: {name: "orders-vtadmin-rbac", key: "rbac.yaml"} @exact()
		readOnly: false
		apiAddresses: ["http://localhost:14001"]
	}
}

"refuses VTAdmin that anyone could change the cluster through": test.#ComponentRender & _c & {
	parameter: vtadmin: {}
	expect: error: =~"vtadmin with no rbac lets anyone who reaches it change the cluster"
}

"runs VTAdmin read-only with no RBAC file": test.#ComponentRender & _c & {
	parameter: vtadmin: readOnly: true
	expect: output: spec: vtadmin: {readOnly: true, rbac?: _|_}
}

"monitors every Vitess pod, with an exporter beside each mysqld": test.#ComponentRender & _k & {
	parameter: monitoring: true
	expect: {
		output: {
			metadata: annotations: "vitess.oam.dev/monitoring": "true"
			spec: keyspaces: [{partitionings: [{equal: shardTemplate: tabletPools: [{mysqldExporter: resources: _}]}]}]
		}
		outputs: podmonitor: {
			apiVersion: "monitoring.coreos.com/v1"
			kind:       "PodMonitor"
			spec: {
				selector: {
					matchLabels: {"planetscale.com/cluster": "orders"} @exact()
				}
				podMetricsEndpoints: [{port: "web"}, {port: "metrics"}] @exact()
			}
		}
	}
}

"places every Vitess pod on amd64 nodes": test.#ComponentRender & _k & {
	parameter: affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["amd64"]}]}]
	expect: output: spec: {
		globalLockserver: etcd: affinity: nodeAffinity: _
		cells: [{gateway: affinity: nodeAffinity: _}]
		vitessDashboard: affinity: nodeAffinity: _
		keyspaces: [{vitessOrchestrator: affinity: nodeAffinity: _, partitionings: [{equal: shardTemplate: tabletPools: [{affinity: nodeAffinity: _}]}]}]
	}
}

"rolls out only when released, with the External strategy": test.#ComponentRender & _c & {
	parameter: updateStrategy: "External"
	expect: output: spec: updateStrategy: type: "External"
}

// --- status ---

_live: {
	metadata: {name: "orders", namespace: "vitess", generation: *3 | int}
	spec: {
		cells: [{name: "zone1", gateway: authentication: static: secret: name: "orders-users"}]
		keyspaces: *[{name: "commerce"}, {name: "customer"}] | [...]
	}
	status: {
		observedGeneration: 3
		vitessDashboard: serviceName: "orders-vtctld-2a6c4ef0"
		cells: zone1: gatewayAvailable: *"True" | string
		keyspaces: {
			commerce: {desiredShards: 1, readyShards: 1, desiredTablets: 2, readyTablets: 2, updatedTablets: *2 | int}
			customer: {desiredShards: 2, readyShards: 2, desiredTablets: 4, readyTablets: *4 | int, updatedTablets: 4}
		}
	}
}

"healthy when every keyspace's shards and tablets are ready and vtgate is up": test.#ComponentStatus & _c & {
	observed: output: _live
	expect: {
		healthy: true
		message: "commerce 1/1 shards, 2/2 tablets; customer 2/2 shards, 4/4 tablets; vtgate ready"
		details: {host: "orders.vitess.svc", port: "3306", usersSecret: "orders-users", keyspaces: "commerce,customer", vtctld: "orders-vtctld-2a6c4ef0", tls: "false"}
	}
}

"unhealthy until the operator takes up the spec": test.#ComponentStatus & _c & {
	observed: output: _live & {metadata: generation: 4}
	expect: {healthy: false, message: "Waiting for the operator to take up the cluster's spec (generation 4)"}
}

"unhealthy while a keyspace's tablets come up, naming it": test.#ComponentStatus & _c & {
	observed: output: _live & {status: keyspaces: customer: readyTablets: 3}
	expect: {healthy: false, message: "Waiting for keyspace customer 2/2 shards, 3/4 tablets"}
}

"unhealthy while a keyspace isn't deployed yet": test.#ComponentStatus & _c & {
	observed: output: _live & {spec: keyspaces: [{name: "commerce"}, {name: "customer"}, {name: "billing"}]}
	expect: {healthy: false, message: "Waiting for keyspace billing not deployed yet"}
}

"unhealthy while vtgate is down in a cell": test.#ComponentStatus & _c & {
	observed: output: _live & {status: cells: zone1: gatewayAvailable: "False"}
	expect: {healthy: false, message: "vtgate isn't available yet in cell zone1"}
}

"unhealthy while a keyspace taken out still runs, saying what to do": test.#ComponentStatus & _c & {
	observed: output: _live & {status: orphanedKeyspaces: legacy: {reason: "TurndownPending", message: "keyspace must be idle"}}
	expect: {healthy: false, message: "keyspace legacy is out of keyspaces but still running: keyspace must be idle"}
}

"unhealthy while an Immediate rollout restarts tablets, so later steps wait for it": test.#ComponentStatus & _c & {
	observed: output: _live & {status: keyspaces: commerce: updatedTablets: 1}
	expect: {healthy: false, message: "Rolling out keyspace commerce: 1/2 tablets updated"}
}

"healthy with an External rollout waiting, saying so": test.#ComponentStatus & _c & {
	observed: output: _live & {spec: updateStrategy: type: "External", status: keyspaces: commerce: {pendingChanges: "vttablet image", updatedTablets: 0}}
	expect: {healthy: true, message: "commerce 1/1 shards, 2/2 tablets; customer 2/2 shards, 4/4 tablets; vtgate ready. commerce has changes waiting to roll out: vttablet image"}
}

"warns while anyone may sign in with no password": test.#ComponentStatus & _c & {
	observed: output: _live & {metadata: annotations: "vitess.oam.dev/passwordless": "true"}
	expect: {healthy: true, message: =~"^Warning: vtgate lets anyone in with no password \\(allowPasswordless\\). commerce"}
}

"unhealthy before any status": test.#ComponentStatus & _c & {
	observed: output: {metadata: {name: "orders", generation: 1}}
	expect: {healthy: false, message: "Waiting for the operator to take up the cluster's spec (generation 1)"}
}
