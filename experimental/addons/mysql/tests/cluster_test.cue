import (
	"strings"
	"vela/test"
)

_k: definition: "mysql/v1alpha1/cluster"
_c: _k & {context: {name: "shop-db", appName: "shop", namespace: "mysql", appNamespace: "mysql"}}
_config: """
	[mysqld]
	sql_generate_invisible_primary_key=ON
	disabled_storage_engines="MyISAM,BLACKHOLE,FEDERATED,ARCHIVE,MEMORY"

	"""
_managed: "app.kubernetes.io/managed-by": "percona-server-mysql-operator"

"three members and two proxies on Percona's own images, protected, its volumes kept, isolated": test.#ComponentRender & _c & {
	expect: {
		output: {
			apiVersion: "ps.percona.com/v1"
			kind:       "PerconaServerMySQL"
			metadata: {
				name:      "shop-db"
				namespace: "mysql"
				labels: "mysql.oam.dev/deletion-protection": "true"
				finalizers: ["percona.com/delete-mysql-pods-in-order"] @exact()
			}
			spec: {
				crVersion: "1.3.0"
				unsafeFlags: {mysqlSize: false, proxySize: false} @exact()
				updateStrategy: "SmartUpdate"
				upgradeOptions: {apply: "disabled"} @exact()
				storageScaling: {enableVolumeScaling: true} @exact()
				sslSecretName: "shop-db-ssl"
				tls: {SANs: ["shop-db-haproxy", "shop-db-haproxy.mysql", "shop-db-haproxy.mysql.svc"] @exact()} @exact()
				mysql: {
					clusterType:  "group-replication"
					autoRecovery: true
					size:         3
					image:        "percona/percona-server:8.4.11-11.1"
					resources: {requests: {cpu: "600m", memory: "2Gi"} @exact()} @exact()
					configuration: _config
					volumeSpec: persistentVolumeClaim: {accessModes: ["ReadWriteOnce"], resources: requests: storage: "10Gi"} @exact()
					podDisruptionBudget: maxUnavailable: 1
					affinity: {antiAffinityTopologyKey: "kubernetes.io/hostname"} @exact()
				} @exact()
				proxy: {haproxy: {
					enabled: true
					size:    2
					image:   "percona/haproxy:2.8.29-1"
					resources: requests: {cpu: "100m", memory: "128Mi"}
					podDisruptionBudget: maxUnavailable: 1
					affinity: {antiAffinityTopologyKey: "kubernetes.io/hostname"} @exact()
				} @exact()} @exact()
				orchestrator: {enabled: false} @exact()
				toolkit: {image: "percona/percona-toolkit:3.7.2-1"} @exact()
				backup: {enabled: true, image: "percona/percona-xtrabackup:8.4.0-7.1", pitr: {enabled: false}} @exact()
			} @exact()
		}
		outputs: {
			"network-policy-proxy": {
				kind: "NetworkPolicy"
				metadata: {name: "shop-db-proxy", namespace: "mysql"}
				spec: {
					podSelector: matchLabels: {"app.kubernetes.io/instance": "shop-db", "app.kubernetes.io/component": "proxy", _managed} @exact()
					policyTypes: ["Ingress"] @exact()
					ingress: [{
						ports: [{port: 3306, protocol: "TCP"}, {port: 3307, protocol: "TCP"}] @exact()
						from: [{podSelector: {}}] @exact()
					}, {
						ports?: _|_
						from: [{podSelector: matchLabels: _managed}, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "mysql-system"}] @exact()
					}] @exact()
				}
			}
			"network-policy-mysql": {
				kind: "NetworkPolicy"
				metadata: {name: "shop-db-mysql", namespace: "mysql"}
				spec: {
					podSelector: matchLabels: {"app.kubernetes.io/instance": "shop-db", "app.kubernetes.io/component": "database", _managed} @exact()
					policyTypes: ["Ingress"] @exact()
					ingress: [{from: [{podSelector: matchLabels: _managed}, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "mysql-system"}] @exact()}] @exact()
				}
			}
		} @exact()
	}
}

// --- size and storage ---

"one instance and one proxy need the operator's unsafe flags, and no disruption budget": test.#ComponentRender & _c & {
	parameter: {instances: 1, proxies: 1, spread: "none"}
	expect: output: spec: {
		unsafeFlags: {mysqlSize: true, proxySize: true} @exact()
		mysql: {size: 1, podDisruptionBudget?: _|_, affinity: antiAffinityTopologyKey: "none"}
		proxy: haproxy: {size: 1, podDisruptionBudget?: _|_, affinity: antiAffinityTopologyKey: "none"}
	}
}

"refuses an even number of instances, which can't outvote a lost half": test.#ComponentRender & _c & {
	parameter: instances: 2
	expect: error:        _
}

"refuses a MySQL release the addon has no images for": test.#ComponentRender & _c & {
	parameter: version: "8.0"
	expect: error:      =~"version 8\\.0 isn't one this addon runs: 8\\.4 is the only one so far"
}

"refuses no proxies": test.#ComponentRender & _c & {
	parameter: proxies: 0
	expect: error:      _
}

"spread zone puts each member and proxy in a zone of its own": test.#ComponentRender & _c & {
	parameter: spread: "zone"
	expect: output: spec: {
		mysql: affinity: antiAffinityTopologyKey:          "topology.kubernetes.io/zone"
		proxy: haproxy: affinity: antiAffinityTopologyKey: "topology.kubernetes.io/zone"
	}
}

"storage takes a size and a class": test.#ComponentRender & _c & {
	parameter: storage: {size: "50Gi", class: "fast"}
	expect: output: spec: mysql: volumeSpec: persistentVolumeClaim: {resources: requests: storage: "50Gi", storageClassName: "fast"}
}

"resources, placement and tolerations reach every pod of the cluster": test.#ComponentRender & _c & {
	parameter: {
		users: [{name: "shop", databases: ["shop"]}]
		resources: {requests: {cpu: "1", memory: "4Gi"}, limits: memory: "4Gi"}
		nodeSelector: pool: "data"
		tolerations: [{key: "dedicated", value: "data", effect: "NoSchedule"}]
	}
	let Tol = [{key: "dedicated", operator: "Equal", value: "data", effect: "NoSchedule"}]
	expect: {
		output: spec: {
			mysql: {resources: {requests: {cpu: "1", memory: "4Gi"}, limits: memory: "4Gi"}, nodeSelector: pool: "data", tolerations: Tol @exact()}
			proxy: haproxy: {nodeSelector: pool: "data", tolerations: Tol @exact()}
		}
		outputs: "users-job": spec: template: spec: {nodeSelector: pool: "data", tolerations: Tol @exact()}
	}
}

"your my.cnf lines follow the addon's, so they win": test.#ComponentRender & _c & {
	parameter: configuration: "max_connections=500"
	expect: output: spec: mysql: configuration: _config + "max_connections=500"
}

"image replaces MySQL's alone": test.#ComponentRender & _c & {
	parameter: image: "registry.example.com/percona-server:8.4.11-custom"
	expect: output: spec: {
		mysql: image: "registry.example.com/percona-server:8.4.11-custom"
		proxy: haproxy: image: "percona/haproxy:2.8.29-1"
	}
}

"imageRegistry prefixes every image": test.#ComponentRender & _c & {
	parameter: {imageRegistry: "registry.example.com/hub", monitoring: true, users: [{name: "shop", databases: ["shop"]}]}
	expect: {
		output: spec: {
			mysql: {
				image: "registry.example.com/hub/percona/percona-server:8.4.11-11.1"
				sidecars: [{image: "registry.example.com/hub/prom/mysqld-exporter:v0.21.0"}]
			}
			proxy: haproxy: image: "registry.example.com/hub/percona/haproxy:2.8.29-1"
			toolkit: image: "registry.example.com/hub/percona/percona-toolkit:3.7.2-1"
			backup: image:  "registry.example.com/hub/percona/percona-xtrabackup:8.4.0-7.1"
		}
		outputs: "users-job": spec: template: spec: containers: [{image: =~"^registry\\.example\\.com/hub/alpine/k8s:"}]
	}
}

// --- users ---

"a user's password is made by a Job into a Secret of its own, and the operator reads it from there by name": test.#ComponentRender & _c & {
	parameter: users: [{name: "shop", databases: ["shop", "carts"]}, {name: "Shop_RO", databases: ["shop"], grants: ["SELECT", "SHOW VIEW"], secret: "reports-login"}]
	expect: {
		output: spec: users: [{
			name: "shop"
			dbs: ["shop", "carts"] @exact()
			grants: ["ALL"] @exact()
			passwordSecretRef: {name: "shop-db-shop", key: "password"} @exact()
		}, {
			name: "Shop_RO"
			dbs: ["shop"] @exact()
			grants: ["SELECT", "SHOW VIEW"] @exact()
			passwordSecretRef: {name: "reports-login", key: "password"} @exact()
		}] @exact()
		outputs: {
			"users-job": {
				apiVersion: "batch/v1"
				kind:       "Job"
				metadata: {name: =~"^shop-db-users-[0-9a-f]{10}$", namespace: "mysql", finalizers: ["foregroundDeletion"] @exact()}
				spec: {
					backoffLimit: 1000
					template: spec: {
						serviceAccountName: "shop-db-users"
						restartPolicy:      "OnFailure"
						securityContext: {runAsNonRoot: true, seccompProfile: type: "RuntimeDefault"}
						containers: [{
							name: "users"
							command: ["sh", "-c", =~"\nmake shop-db-shop shop shop\nmake reports-login Shop_RO shop\nready shop\nready Shop_RO$"]
							env: [{name: "HOST", value: "shop-db-haproxy.mysql.svc"}, {name: "INTERNAL", value: "shop-db-internal-custom-users"}] @contains()
							securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
						}]
						volumes: [{name: "tmp", emptyDir: medium: "Memory"}] @exact()
					}
				}
			}
			"users-account": {kind: "ServiceAccount", metadata: {name: "shop-db-users", namespace: "mysql"}}
			"users-role": rules: [
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"] @exact()},
				{apiGroups: [""], resources: ["secrets"], resourceNames: ["shop-db-shop", "reports-login", "shop-db-internal-custom-users"] @exact(), verbs: ["get"] @exact()},
			] @exact()
			"users-binding": {
				roleRef: {kind: "Role", name: "shop-db-users"}
				subjects: [{kind: "ServiceAccount", name: "shop-db-users", namespace: "mysql"}] @exact()
			}
		}
	}
}

"an underscore and capitals in a user's name become a dash and small letters in its Secret's": test.#ComponentRender & _c & {
	parameter: users: [{name: "Order_Writer", databases: ["orders"]}]
	expect: output: spec: users: [{passwordSecretRef: name: "shop-db-order-writer"}]
}

"no users, no Job": test.#ComponentRender & _c & {
	expect: {
		output: spec: users?: _|_
		outputs: {"users-job"?: _|_, "users-role"?: _|_}
	}
}

"refuses the operator's own accounts, whatever their case": test.#ComponentRender & _c & {
	parameter: users: [{name: "Root", databases: ["shop"]}]
	expect: error: =~"users: Root is one of the operator's own accounts"
}

"refuses monitor, which the metrics exporter signs in as": test.#ComponentRender & _c & {
	parameter: users: [{name: "monitor", databases: ["shop"]}]
	expect: error: =~"users: monitor is one of the operator's own accounts"
}

"refuses a user listed twice": test.#ComponentRender & _c & {
	parameter: users: [{name: "shop", databases: ["shop"]}, {name: "shop", databases: ["carts"]}]
	expect: error: =~"users: shop is listed twice"
}

"refuses a user whose Secret is the operator's own": test.#ComponentRender & _c & {
	parameter: users: [{name: "secrets", databases: ["shop"]}]
	expect: error: =~"users: secrets's Secret would be shop-db-secrets, which the operator keeps"
}

"refuses the operator's record of the users as a user's Secret": test.#ComponentRender & _c & {
	parameter: users: [{name: "shop", databases: ["shop"], secret: "shop-db-internal-custom-users"}]
	expect: error: =~"which the operator keeps for the cluster itself"
}

"refuses two users in one Secret": test.#ComponentRender & _c & {
	parameter: users: [{name: "shop_ro", databases: ["shop"]}, {name: "Shop_ro", databases: ["shop"]}]
	expect: error: =~"users: shop_ro and Shop_ro would share Secret shop-db-shop-ro"
}

"refuses a user with no databases": test.#ComponentRender & _c & {
	parameter: users: [{name: "shop", databases: []}]
	expect: error: _
}

"refuses a database name that needs quoting": test.#ComponentRender & _c & {
	parameter: users: [{name: "shop", databases: ["shop-1"]}]
	expect: error: _
}

"refuses a user name with a quote in it": test.#ComponentRender & _c & {
	parameter: users: [{name: "shop'x", databases: ["shop"]}]
	expect: error: _
}

"refuses a grant with SQL in it": test.#ComponentRender & _c & {
	parameter: users: [{name: "shop", databases: ["shop"], grants: ["SELECT; DROP"]}]
	expect: error: _
}

"refuses no grants, which the operator's docs and code read differently": test.#ComponentRender & _c & {
	parameter: users: [{name: "shop", databases: ["shop"], grants: []}]
	expect: error: _
}

// --- names ---

"takes the longest name the operator does": test.#ComponentRender & _k & {
	context: {name: strings.Repeat("a", 22), namespace: "mysql"}
	expect: output: metadata: name: strings.Repeat("a", 22)
}

"refuses a name the operator can't take, saying how long it may be": test.#ComponentRender & _k & {
	context: {name: strings.Repeat("a", 23), namespace: "mysql"}
	expect: error: =~"is 23 characters, and the operator takes a cluster name of 22 at most"
}

"refuses a name starting with a digit": test.#ComponentRender & _k & {
	context: {name: "1shop", namespace: "mysql"}
	expect: error: =~"1shop can't name a cluster: start with a letter"
}

// --- backups ---

"backups go to the bucket on a schedule, the keys from a Secret by name": test.#ComponentRender & _c & {
	parameter: backup: {
		s3: {bucket: "shop-backups", endpoint: "http://s3.storage:8333", region: "eu-west-1", prefix: "mysql/shop", credentials: secret: "shop-backup-s3"}
		schedule: "0 2 * * *"
		keep:     14
	}
	expect: output: spec: backup: {
		enabled: true
		storages: {main: {
			type: "s3"
			s3: {bucket: "shop-backups", endpointUrl: "http://s3.storage:8333", region: "eu-west-1", prefix: "mysql/shop", credentialsSecret: "shop-backup-s3"} @exact()
			verifyTLS: true
		} @exact()} @exact()
		schedule: [{name: "scheduled", schedule: "0 2 * * *", keep: 14, storageName: "main", type: "full"}] @exact()
	}
}

"with no schedule, only the backup step takes them": test.#ComponentRender & _c & {
	parameter: backup: s3: {bucket: "shop-backups", credentials: secret: "shop-backup-s3"}
	expect: output: spec: backup: {
		storages: main: s3: {bucket: "shop-backups", region: "us-east-1", credentialsSecret: "shop-backup-s3"} @exact()
		schedule?: _|_
	}
}

"refuses a schedule with nowhere to send it": test.#ComponentRender & _c & {
	parameter: backup: schedule: "0 2 * * *"
	expect: error:               _
}

"refuses a bucket with a path in it": test.#ComponentRender & _c & {
	parameter: backup: s3: {bucket: "shop-backups/mysql", credentials: secret: "k"}
	expect: error: _
}

"refuses an endpoint with no scheme": test.#ComponentRender & _c & {
	parameter: backup: s3: {bucket: "shop-backups", endpoint: "s3.storage:8333", credentials: secret: "k"}
	expect: error: _
}

"refuses a schedule that isn't a cron line": test.#ComponentRender & _c & {
	parameter: backup: {s3: {bucket: "shop-backups", credentials: secret: "k"}, schedule: "nightly"}
	expect: error: _
}

"refuses keeping no scheduled backups": test.#ComponentRender & _c & {
	parameter: backup: {s3: {bucket: "shop-backups", credentials: secret: "k"}, schedule: "0 2 * * *", keep: 0}
	expect: error: _
}

// --- deletion ---

"turning deletion protection off is a label the addon's policy reads": test.#ComponentRender & _c & {
	parameter: deletionProtection: false
	expect: output: metadata: labels: "mysql.oam.dev/deletion-protection": "false"
}

"deleteVolumes takes the volumes and the operator's passwords with the cluster": test.#ComponentRender & _c & {
	parameter: deleteVolumes: true
	expect: output: metadata: finalizers: ["percona.com/delete-mysql-pods-in-order", "percona.com/delete-mysql-pvc"] @exact()
}

// --- isolation, TLS, monitoring ---

"shareWith lets more namespaces reach the proxies, never MySQL itself": test.#ComponentRender & _c & {
	parameter: shareWith: ["shop", "reports"]
	expect: outputs: {
		"network-policy-proxy": spec: ingress: [{from: [{podSelector: {}}, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "shop"}, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "reports"}] @exact()}, _] @exact()
		"network-policy-mysql": spec: ingress: [_] @exact()
	}
}

"operatorNamespace lets in an operator run elsewhere": test.#ComponentRender & _c & {
	parameter: operatorNamespace: "percona"
	expect: outputs: {
		"network-policy-proxy": spec: ingress: [_, {from: [_, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "percona"}]}]
		"network-policy-mysql": spec: ingress: [{from: [_, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "percona"}]}]
	}
}

"isolation false renders no policy, so any pod connects": test.#ComponentRender & _c & {
	parameter: isolation: false
	expect: outputs: {"network-policy-proxy"?: _|_, "network-policy-mysql"?: _|_}
}

"refuses shareWith with isolation off": test.#ComponentRender & _c & {
	parameter: {isolation: false, shareWith: ["shop"]}
	expect: error: =~"shareWith opens the isolation policy"
}

"tls takes its certificate from a ClusterIssuer by default, for the names clients use": test.#ComponentRender & _c & {
	parameter: tls: issuer: name: "internal-ca"
	expect: output: spec: tls: {
		SANs: ["shop-db-haproxy.mysql.svc"] @contains()
		issuerConf: {group: "cert-manager.io", kind: "ClusterIssuer", name: "internal-ca"} @exact()
	}
}

"tls from an Issuer in the namespace": test.#ComponentRender & _c & {
	parameter: tls: issuer: {name: "ca", kind: "Issuer"}
	expect: output: spec: tls: issuerConf: kind: "Issuer"
}

"monitoring adds an exporter reading monitor's password by reference, a PodMonitor, and lets Prometheus in": test.#ComponentRender & _c & {
	parameter: {monitoring: true, monitoringNamespace: "observability"}
	expect: {
		output: spec: mysql: sidecars: [{
			name:  "metrics"
			image: "prom/mysqld-exporter:v0.21.0"
			args: ["--mysqld.address=127.0.0.1:3306", "--mysqld.username=monitor", "--tls.insecure-skip-verify", "--collect.perf_schema.replication_group_members", "--collect.perf_schema.replication_group_member_stats"] @exact()
			env: [{name: "MYSQLD_EXPORTER_PASSWORD", valueFrom: secretKeyRef: {name: "shop-db-secrets", key: "monitor"}}] @exact()
			ports: [{name: "metrics", containerPort: 9104}]
			securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, runAsNonRoot: true, runAsUser: 65534, capabilities: drop: ["ALL"]}
		}] @exact()
		outputs: {
			"pod-monitor": {
				kind: "PodMonitor"
				spec: {
					selector: matchLabels: {"app.kubernetes.io/instance": "shop-db", "app.kubernetes.io/component": "database"}
					podMetricsEndpoints: [{port: "metrics"}] @exact()
				}
			}
			"network-policy-mysql": spec: ingress: [_, {ports: [{port: 9104, protocol: "TCP"}] @exact(), from: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "observability"}] @exact()}] @exact()
		}
	}
}

"no exporter unless asked for": test.#ComponentRender & _c & {
	expect: {
		output: spec: mysql: sidecars?: _|_
		outputs: "pod-monitor"?: _|_
	}
}

// --- status ---

_cu: _c & {parameter: users: [{name: "shop", databases: ["shop"]}]}

_live: {
	_size:  *3 | int
	_ready: *3 | int
	_state: *"ready" | string
	_conds: *[{type: "Ready", status: "True", reason: "Ready", message: ""}] | [...]
	_logins: *["shop-db-shop"] | [...string]
	apiVersion: "ps.percona.com/v1"
	kind:       "PerconaServerMySQL"
	metadata: {name: "shop-db", namespace: "mysql"}
	spec: {
		sslSecretName: "shop-db-ssl"
		mysql: size: _size
		proxy: haproxy: size: 2
		users: [for s in _logins {name: "u", passwordSecretRef: {name: s, key: "password"}}]
		...
	}
	status: {
		state: _state
		mysql: {size: 3, ready: _ready, state: _state, version: "8.4.11-11"}
		haproxy: {size: 2, ready: 2, state: "ready"}
		conditions: _conds
	}
}
_made: {status: succeeded: 1}
_making: {status: active: 1}

"healthy once every member and proxy is ready and the users are made": test.#ComponentStatus & _cu & {
	observed: {output: _live, outputs: "users-job": _made}
	expect: {
		healthy: true
		message: "3/3 MySQL and 2/2 proxies ready at shop-db-haproxy.mysql.svc:3306"
		details: {host: "shop-db-haproxy.mysql.svc", port: "3306", readPort: "3307", secrets: "shop-db-shop", caSecret: "shop-db-ssl", version: "8.4.11-11"} @exact()
	}
}

"unhealthy until the users can sign in, which the cluster's state doesn't say": test.#ComponentStatus & _cu & {
	observed: {output: _live, outputs: "users-job": _making}
	expect: {healthy: false, message: "3/3 MySQL and 2/2 proxies ready, making the users"}
}

"healthy with no users to make": test.#ComponentStatus & _c & {
	observed: output: _live & {_logins: []}
	expect: {healthy: true, details: secrets?: _|_}
}

"unhealthy while the operator hasn't taken up another size": test.#ComponentStatus & _cu & {
	observed: {output: _live & {_size: 5}, outputs: "users-job": _made}
	expect: healthy: false
}

"unhealthy while a member is down, with the counts": test.#ComponentStatus & _cu & {
	observed: {output: _live & {_ready: 2, _state: "initializing"}, outputs: "users-job": _made}
	expect: {healthy: false, message: "initializing: 2/3 MySQL and 2/2 proxies ready"}
}

"says what the operator can't do": test.#ComponentStatus & _cu & {
	observed: {output: _live & {_state: "error", _conds: [{type: "Error", status: "True", reason: "ErrorReconcile", message: "reconcile: custom users: Secret not found"}]}, outputs: "users-job": _made}
	expect: {healthy: false, message: "reconcile: custom users: Secret not found (3/3 MySQL and 2/2 proxies ready)"}
}

"says every member stopped at once, and where to look": test.#ComponentStatus & _cu & {
	observed: {output: _live & {_state: "error", _conds: [{type: "Error", status: "True", reason: "FullClusterCrashDetected", message: "Full cluster crash detected"}]}, outputs: "users-job": _made}
	expect: {healthy: false, message: "Every member stopped at once, and the operator is recovering the cluster: 3/3 MySQL and 2/2 proxies ready. See the failover guide if this lasts"}
}

"says a paused cluster is stopped, as a restore leaves it": test.#ComponentStatus & _cu & {
	observed: {output: _live & {_ready: 0, _state: "paused", spec: pause: true}, outputs: "users-job": _made}
	expect: {healthy: false, message: "Stopped (pause), as during a restore: 0/3 MySQL and 2/2 proxies ready"}
}

"unhealthy before the operator reports anything": test.#ComponentStatus & _c & {
	observed: output: {metadata: {name: "shop-db", namespace: "mysql"}, spec: {mysql: size: 3, proxy: haproxy: size: 2}}
	expect: {healthy: false, message: "Waiting for the operator to deploy it"}
}

"one instance sends reads to the primary's port, as nothing serves the other": test.#ComponentStatus & _c & {
	observed: output: {metadata: {name: "shop-db", namespace: "mysql"}, spec: {mysql: size: 1, proxy: haproxy: size: 1}, status: {state: "ready", mysql: ready: 1, haproxy: ready: 1}}
	expect: {healthy: true, details: readPort: "3306"}
}

"the details name two users' Secrets": test.#ComponentStatus & _cu & {
	observed: {output: _live & {_logins: ["a", "b"]}, outputs: "users-job": _made}
	expect: details: secrets: "a, b"
}

"and count the rest": test.#ComponentStatus & _cu & {
	observed: {output: _live & {_logins: ["a", "b", "c", "d"]}, outputs: "users-job": _made}
	expect: details: secrets: "a, b and 2 more"
}
