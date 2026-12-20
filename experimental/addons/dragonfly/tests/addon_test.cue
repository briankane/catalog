import "vela/test"

_a: addon: ".."
_p2p: _a & {parameter: mode: "p2p"}
_k3s: "/var/lib/rancher/k3s/agent/etc/containerd/config.toml"

// --- the chart ---

"installs the dragonfly chart 1.11.3, released as dragonfly in dragonfly-system after the addon's own pieces": test.#AddonRender & _a & {
	expect: components: dragonfly: {
		dependsOn: ["dragonfly-namespace", "dragonfly-config", "dragonfly-secrets-access", =~"^dragonfly-secrets-[0-9a-f]{10}$", "dragonfly-database", "dragonfly-cache"] @exact()
		properties: {
			chart: {source: "dragonfly", repoURL: "https://dragonflyoss.github.io/helm-charts", version: "1.11.3"}
			release: {name: "dragonfly", namespace: "dragonfly-system"}
		}
	}
}

"turns off the chart's databases and the injector, whatever the mode": test.#AddonRender & _a & {
	expect: components: dragonfly: properties: values: {
		mysql: {enable: false} @exact()
		postgres: {enable: false} @exact()
		redis: {enable: false} @exact()
		injector: {enable: false} @exact()
	}
}

"keeps the client's proxy on loopback, on the host network": test.#AddonRender & _p2p & {
	expect: components: dragonfly: properties: values: client: config: proxy: {server: {ip: "127.0.0.1"} @exact()} @exact()
}

"pins the init containers' busybox by digest, not latest": test.#AddonRender & _a & {
	_bb: {registry: "docker.io", repository: "library/busybox", tag: "1.37.0", digest: "sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028"}
	expect: components: dragonfly: properties: values: {
		manager: initContainer: image:    _bb @exact()
		scheduler: initContainer: image:  _bb @exact()
		seedClient: initContainer: image: _bb @exact()
		client: initContainer: image:     _bb @exact()
	}
}

"one scheduler and one seed peer with a 20Gi cache, the client clearing its cache from 90% to 70%": test.#AddonRender & _p2p & {
	expect: components: dragonfly: properties: values: {
		scheduler: replicas: 1
		seedClient: {
			replicas: 1
			persistence: {size: "20Gi"} @exact()
		}
		client: config: gc: policy: {diskHighThresholdPercent: 90, diskLowThresholdPercent: 70} @exact()
		global: {imageRegistry: "docker.io"} @exact()
	}
}

"maps replicas, the seed cache, its class and the cache thresholds": test.#AddonRender & _p2p & {
	parameter: {
		scheduler: replicas: 3
		seedPeers: {replicas: 2, cacheSize: "50Gi", storageClass: "fast"}
		clientCache: {diskHighPercent: 80, diskLowPercent: 60}
	}
	expect: components: dragonfly: properties: values: {
		scheduler: replicas: 3
		seedClient: {replicas: 2, persistence: {size: "50Gi", storageClass: "fast"} @exact()}
		global: storageClass: "fast"
		client: config: gc: policy: {diskHighThresholdPercent: 80, diskLowThresholdPercent: 60}
	}
}

"values win over a parameter": test.#AddonRender & _p2p & {
	parameter: {scheduler: replicas: 3, values: scheduler: replicas: 5}
	expect: components: dragonfly: properties: values: scheduler: replicas: 5
}

"monitoring turns on every ServiceMonitor and PrometheusRule": test.#AddonRender & _a & {
	parameter: monitoring: true
	_m: {serviceMonitor: enable: true, prometheusRule: enable: true}
	expect: components: dragonfly: properties: values: {
		manager: metrics:    _m
		scheduler: metrics:  _m
		seedClient: metrics: _m
		client: metrics:     _m
	}
}

"monitoring off by default": test.#AddonRender & _a & {
	_m: {serviceMonitor: enable: false, prometheusRule: enable: false}
	expect: components: dragonfly: properties: values: {
		scheduler: metrics: _m
		client: metrics:    _m
	}
}

"the Pods section: control pods' placement, the client's resources and tolerations, images from a mirror": test.#AddonRender & _a & {
	parameter: {
		nodeSelector: pool: "infra"
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
		priorityClassName: "infra"
		resources: requests: {cpu: "100m", memory: "256Mi"}
		nodeTolerations: [{operator: "Exists"}]
		imageRegistry:   "registry.example.com/"
		imagePullSecrets: ["pull"]
	}
	expect: components: dragonfly: properties: values: {
		global: {imageRegistry: "registry.example.com", imagePullSecrets: [{name: "pull"}]} @exact()
		manager: {nodeSelector: pool: "infra", priorityClassName: "infra", tolerations: [{key: "infra"}]}
		scheduler: {nodeSelector: pool: "infra", affinity: nodeAffinity: _, tolerations: [{key: "infra"}]}
		seedClient: {nodeSelector: pool: "infra", priorityClassName: "infra"}
		client: {
			resources: requests: {cpu: "100m", memory: "256Mi"}
			tolerations: [{operator: "Exists"}] @exact()
			priorityClassName: "infra"
			nodeSelector?:     _|_
		}
		manager: initContainer: image: registry: "registry.example.com"
	}
}

// --- the nodes ---

"writes hosts.toml for four registries with its own dfinit, config.toml read-only, the runtime never restarted": test.#AddonRender & _p2p & {
	expect: components: {
		dragonfly: properties: values: client: {
			dfinit: {enable: false} @exact()
			extraVolumes: [
				{name: "storage", emptyDir: {}},
				{name: "logs", emptyDir: {}},
				{name: "dragonfly-dfinit", configMap: name: "dragonfly-dfinit"},
				{name: "containerd-config-dir", hostPath: {path: "/etc/containerd", type: "Directory"}},
				{name: "containerd-config", hostPath: {path: "/etc/containerd/config.toml", type: "File"}},
			] @exact()
			extraInitContainers: [{
				name:  "dfinit"
				image: "docker.io/dragonflyoss/dfinit:v1.5.16@sha256:b86c82c23b46cf159c6febc19d0f3191b41fde5ced8ca19c46e148c51f097ad4"
				command: ["/bin/sh", "-c", =~"names no registry config_path"]
				volumeMounts: [
					{name: "dragonfly-dfinit", mountPath: "/etc/dragonfly"},
					{name: "containerd-config-dir", mountPath: "/etc/containerd"},
					{name: "containerd-config", mountPath: "/etc/containerd/config.toml", readOnly: true},
				] @exact()
				securityContext?: _|_
			}] @exact()
		}
		"dragonfly-config": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "dragonfly-dfinit", namespace: "dragonfly-system"}
			data: "dfinit.yaml": "{\"proxy\":{\"addr\":\"http://127.0.0.1:4001\"},\"containerRuntime\":{\"containerd\":{\"configPath\":\"/etc/containerd/config.toml\",\"proxyAllRegistries\":false,\"registries\":[{\"hostNamespace\":\"docker.io\",\"serverAddr\":\"https://index.docker.io\",\"capabilities\":[\"pull\",\"resolve\"]},{\"hostNamespace\":\"ghcr.io\",\"serverAddr\":\"https://ghcr.io\",\"capabilities\":[\"pull\",\"resolve\"]},{\"hostNamespace\":\"registry.k8s.io\",\"serverAddr\":\"https://registry.k8s.io\",\"capabilities\":[\"pull\",\"resolve\"]},{\"hostNamespace\":\"quay.io\",\"serverAddr\":\"https://quay.io\",\"capabilities\":[\"pull\",\"resolve\"]}]}}}"
		}] @contains()
	}
}

"k3s's config path, one registry, and every registry through the catch-all": test.#AddonRender & _p2p & {
	parameter: {containerdConfig: _k3s, registries: ["ghcr.io"], allRegistries: true}
	expect: components: {
		dragonfly: properties: values: client: extraVolumes: [{}, {}, {}, {hostPath: path: "/var/lib/rancher/k3s/agent/etc/containerd"}, {hostPath: path: _k3s}]
		"dragonfly-config": properties: objects: [{
			kind: "ConfigMap"
			data: "dfinit.yaml": =~#"\{"containerd":\{"configPath":"/var/lib/rancher/k3s/agent/etc/containerd/config.toml","proxyAllRegistries":true,"registries":\[\{"hostNamespace":"ghcr.io","serverAddr":"https://ghcr.io","capabilities":\["pull","resolve"\]\}\]\}"#
		}] @contains()
	}
}

"restartRuntime runs the chart's own dfinit, with its restart container, and none of the addon's": test.#AddonRender & _p2p & {
	parameter: restartRuntime: true
	expect: components: {
		dragonfly: properties: values: client: {
			dfinit: {
				enable: true
				image: digest: "sha256:b86c82c23b46cf159c6febc19d0f3191b41fde5ced8ca19c46e148c51f097ad4"
				config: containerRuntime: containerd: {configPath: "/etc/containerd/config.toml", proxyAllRegistries: false}
				config: proxy: addr: "http://127.0.0.1:4001"
			}
			extraInitContainers?: _|_
			extraVolumes?:        _|_
		}
		"dragonfly-config"?: _|_
	}
}

"runtime none leaves the nodes alone": test.#AddonRender & _p2p & {
	parameter: runtime: "none"
	expect: components: {
		dragonfly: properties: values: client: {
			dfinit: {enable: false} @exact()
			extraInitContainers?: _|_
			extraVolumes?:        _|_
		}
		"dragonfly-config"?: _|_
	}
}

"the namespace is privileged, for the client's host access": test.#AddonRender & _a & {
	expect: components: "dragonfly-namespace": properties: objects: [{
		kind: "Namespace"
		metadata: {name: "dragonfly-system", labels: {"pod-security.kubernetes.io/enforce": "privileged", "pod-security.kubernetes.io/warn": "privileged"} @exact()}
	}] @contains()
}

// --- p2p mode ---

"p2p runs no manager, database, cache or Secrets Job, and the crate's line off": test.#AddonRender & _p2p & {
	expect: components: {
		dragonfly: {
			dependsOn: ["dragonfly-namespace", "dragonfly-config"] @exact()
			properties: values: {
				manager: {enable: false} @exact()
				externalPostgres?: _|_
				externalRedis?:    _|_
				scheduler: extraEnvVars?: _|_
			}
		}
		"dragonfly-database"?:       _|_
		"dragonfly-cache"?:          _|_
		"dragonfly-secrets-access"?: _|_
	}
	expect: application: spec: components: [{name: =~"^dragonfly-secrets-"}] @contains() @not()
	expect: components: "crate-dragonfly": properties: objects: [{kind: "Application", metadata: annotations: "crates.oam.dev/lines": "{\"v1alpha1\":false}", spec: components: [] @exact()}]
}

"p2p asks for neither cloudnative-pg nor valkey": test.#AddonRender & _p2p & {
	expect: plan: dependencies: [{name: "cloudnative-pg" | "valkey"}] @contains() @not()
}

// --- managed mode ---

"managed by default: the manager with every credential from a Secret by reference": test.#AddonRender & _a & {
	expect: components: dragonfly: properties: values: {
		manager: {
			enable:   true
			replicas: 1
			service: type:   "ClusterIP"
			ingress: enable: false
			config: auth: jwt: key: ""
			extraEnvVars: [
				{name: "MANAGER_DATABASE_POSTGRES_PASSWORD", valueFrom: secretKeyRef: {name: "dragonfly-db-app", key: "password"}},
				{name: "MANAGER_DATABASE_REDIS_PASSWORD", valueFrom: secretKeyRef: {name: "dragonfly-cache", key: "password"}},
				{name: "MANAGER_AUTH_JWT_KEY", valueFrom: secretKeyRef: {name: "dragonfly-jwt", key: "key"}},
				{name: "DRAGONFLY_INITIAL_ROOT_PASSWORD", valueFrom: secretKeyRef: {name: "dragonfly-console", key: "password"}},
				{name: "DRAGONFLY_PAT", valueFrom: secretKeyRef: {name: "dragonfly-pat", key: "token"}},
				{name: "PGSSLROOTCERT", value: "/etc/dragonfly/db-ca/ca.crt"},
			] @exact()
			extraVolumes: [{name: "logs"}, {name: "db-ca", secret: {secretName: "dragonfly-db-ca", items: [{key: "ca.crt", path: "ca.crt"}]}}] @exact()
		}
		scheduler: extraEnvVars: [
			{name: "SCHEDULER_DATABASE_REDIS_PASSWORD", valueFrom: secretKeyRef: {name: "dragonfly-cache", key: "password"}},
			{name: "SCHEDULER_JOB_REDIS_PASSWORD", valueFrom: secretKeyRef: {name: "dragonfly-cache", key: "password"}},
		] @exact()
		externalPostgres: {host: "dragonfly-db-rw.dragonfly-system.svc", port: 5432, username: "dragonfly", password: "", database: "manager", sslMode: "verify-full"} @exact()
		externalRedis: {addrs: ["dragonfly-cache.valkey.svc:6379"], password: ""} @exact()
	}
}

_preheatLine: {
	properties: objects: [{
		kind: "Application"
		metadata: annotations: "crates.oam.dev/lines": "{\"v1alpha1\":true}"
		spec: components: [{name: "dragonfly-v1alpha1-defs", properties: objects: [{metadata: name: "dragonfly-v1alpha1-preheat-images"}, {metadata: name: "dragonfly-v1alpha1-preheat"}]}] @exact()
	}]
}

"managed depends on cloudnative-pg and valkey, and ships the preheat step and trait": test.#AddonRender & _a & {
	expect: plan: {
		scenarios: {managed: true, preheat: true}
		dependencies: [{name: "cloudnative-pg", version: ">=1.0.0"}, {name: "valkey", version: ">=1.0.0"}] @contains()
	}
	expect: components: "crate-dragonfly": _preheatLine
}

"a PostgreSQL cluster for the manager, from CloudNativePG": test.#AddonRender & _a & {
	parameter: managed: {replicas: 2, database: {instances: 3, size: "10Gi", storageClass: "fast"}}
	expect: components: {
		"dragonfly-database": {
			dependsOn: ["dragonfly-namespace"]
			properties: objects: [{
				apiVersion: "postgresql.cnpg.io/v1"
				kind:       "Cluster"
				metadata: {name: "dragonfly-db", namespace: "dragonfly-system"} @exact()
				spec: {
					instances: 3
					storage: {size: "10Gi", storageClass: "fast"} @exact()
					bootstrap: initdb: {database: "manager", owner: "dragonfly"} @exact()
				} @exact()
			}] @exact()
		}
		dragonfly: properties: values: manager: replicas: 2
	}
}

"a Valkey for the cache, in valkey's namespace, open only to dragonfly-system, with the generated password": test.#AddonRender & _a & {
	expect: components: "dragonfly-cache": {
		dependsOn: [=~"^dragonfly-secrets-[0-9a-f]{10}$"] @exact()
		properties: objects: [{
			apiVersion: "hyperspike.io/v1"
			kind:       "Valkey"
			metadata: {name: "dragonfly-cache", namespace: "valkey"} @exact()
			spec: {
				image:         "ghcr.io/hyperspike/valkey:9.2.1"
				standalone:    true
				replicas:      0
				anonymousAuth: false
				servicePassword: {name: "dragonfly-cache", key: "password"} @exact()
				persistence: {mode: "none"} @exact()
				emptyDir: {}
				networkPolicy: {
					enabled: true
					type:    "Kubernetes"
					clients: [{podSelector: {}}, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "dragonfly-system"}] @exact()
				} @exact()
			} @exact()
		}] @exact()
	}
}

"the cache in another namespace valkey-operator works in": test.#AddonRender & _a & {
	parameter: managed: cache: namespace: "caches"
	expect: components: {
		"dragonfly-cache": properties: objects: [{metadata: namespace: "caches"}]
		dragonfly: properties: values: externalRedis: addrs: ["dragonfly-cache.caches.svc:6379"]
	}
}

"keeps the manager's REST port, where sign-up is open, to vela-system and namespaces allowed to preheat": test.#AddonRender & _a & {
	expect: components: "dragonfly-config": properties: objects: [{
		kind: "NetworkPolicy"
		metadata: {name: "dragonfly-manager-rest", namespace: "dragonfly-system"}
		spec: {
			podSelector: matchLabels: {app: "dragonfly", component: "manager"} @exact()
			policyTypes: ["Ingress"]
			ingress: [{
				ports: [{port: 8080, protocol: "TCP"}] @exact()
				from: [
					{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "vela-system"},
					{namespaceSelector: matchLabels: "dragonfly.oam.dev/preheat": "true"},
				] @exact()
			}, {
				ports: [{port: 65003, protocol: "TCP"}, {port: 8000, protocol: "TCP"}] @exact()
				from?: _|_
			}] @exact()
		}
	}] @contains()
}

"no network policy in p2p mode, with no manager": test.#AddonRender & _p2p & {
	expect: components: "dragonfly-config": properties: objects: [{kind: "NetworkPolicy"}] @contains() @not()
}

"a console root password Secret of your own replaces the generated one": test.#AddonRender & _a & {
	parameter: console: rootPasswordSecret: {name: "my-root", key: "pw"}
	expect: components: dragonfly: properties: values: manager: extraEnvVars: [
		{name: "DRAGONFLY_INITIAL_ROOT_PASSWORD", valueFrom: secretKeyRef: {name: "my-root", key: "pw"}},
	] @contains()
	expect: components: "dragonfly-secrets-access": properties: objects: [{
		kind: "Role"
		metadata: namespace: "dragonfly-system"
		rules: [{resourceNames: ["dragonfly-jwt", "dragonfly-pat", "dragonfly-cache"] @exact()}] @contains()
	}] @contains()
	expect: application: spec: components: [{name: =~"^dragonfly-secrets-[0-9a-f]{10}$", properties: env: [{name: "CONSOLE", value: "given"}] @contains()}] @contains()
}

// --- the generated Secrets ---

"a hardened Job generates the Secrets, never the addon": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^dragonfly-secrets-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["dragonfly-secrets-access"]
		properties: {
			image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
			cmd: ["sh", "-c", =~"put vela-system dragonfly-preheat authorization"]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "NAMESPACE", value: "dragonfly-system"},
				{name: "CACHE_NAMESPACE", value: "valkey"},
				{name: "CONSOLE", value: "generate"},
			] @exact()
		}
		traits: [{type: "service-account", properties: name: "dragonfly-secrets"}, {
			type: "json-patch"
			properties: operations: [
				{path: "/spec/backoffLimit"},
				{path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534}},
				{path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}},
				{path: "/spec/template/spec/volumes"},
				{path: "/spec/template/spec/containers/0/volumeMounts"},
				{path: "/metadata/finalizers", value: ["foregroundDeletion"]},
			]
		}]
	}] @contains()
}

"the Job's access: each Secret it reads by name, in each namespace, and the Role that owns them": test.#AddonRender & _a & {
	_role: {
		names: [...string]
		out: [
			{apiGroups: [""], resources: ["secrets"], resourceNames: names, verbs: ["get"]},
			{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: ["dragonfly-secrets"], verbs: ["get"]},
		]
	}
	expect: components: "dragonfly-secrets-access": {
		dependsOn: ["dragonfly-namespace"]
		properties: objects: [
			{kind: "ServiceAccount", metadata: {name: "dragonfly-secrets", namespace: "vela-system"}},
			{kind: "Role", metadata: {name: "dragonfly-secrets", namespace: "dragonfly-system"}, rules: (_role & {names: ["dragonfly-console", "dragonfly-jwt", "dragonfly-pat", "dragonfly-cache"]}).out},
			{kind: "RoleBinding", metadata: namespace: "dragonfly-system", subjects: [{kind: "ServiceAccount", name: "dragonfly-secrets", namespace: "vela-system"}]},
			{kind: "Role", metadata: {name: "dragonfly-secrets", namespace: "valkey"}, rules: (_role & {names: ["dragonfly-cache"]}).out},
			{kind: "RoleBinding", metadata: namespace: "valkey"},
			{kind: "Role", metadata: {name: "dragonfly-secrets", namespace: "vela-system"}, rules: (_role & {names: ["dragonfly-preheat"]}).out},
			{kind: "RoleBinding", metadata: namespace: "vela-system"},
		] @exact()
	}
}

"the Secrets Job's pods go with it": test.#AddonRender & _a & {
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "dragonfly-secrets-clean-up"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}] @exact()
	}] @contains()
}

// --- refusals ---

"refuses a credential in values, each by name": test.#AddonRender & _a & {
	parameter: values: externalPostgres: password: "hunter2"
	expect: error: =~"values.externalPostgres.password would put a credential in the Application"
}

"refuses the manager's JWT key in values": test.#AddonRender & _a & {
	parameter: values: manager: config: auth: jwt: key: "ZHJhZ29uZmx5Cg=="
	expect: error: =~"values.manager.config.auth.jwt.key would put a credential"
}

"refuses a Redis password in values": test.#AddonRender & _a & {
	parameter: values: externalRedis: password: "x"
	expect: error: =~"values.externalRedis.password would put a credential"
}

"refuses a sentinel password in values": test.#AddonRender & _a & {
	parameter: values: externalRedis: sentinelPassword: "x"
	expect: error: =~"values.externalRedis.sentinelPassword would put a credential"
}

"refuses the chart's MySQL password in values": test.#AddonRender & _a & {
	parameter: values: mysql: auth: password: "x"
	expect: error: =~"values.mysql.auth.password would put a credential"
}

"refuses the chart's MySQL root password in values": test.#AddonRender & _a & {
	parameter: values: mysql: auth: rootPassword: "x"
	expect: error: =~"values.mysql.auth.rootPassword would put a credential"
}

"refuses the chart's postgres password in values": test.#AddonRender & _a & {
	parameter: values: postgres: auth: password: "x"
	expect: error: =~"values.postgres.auth.password would put a credential"
}

"refuses the chart's redis password in values": test.#AddonRender & _a & {
	parameter: values: redis: auth: aclUsers: default: password: "x"
	expect: error: =~"values.redis.auth.aclUsers.default.password would put a credential"
}

"refuses an external MySQL password in values": test.#AddonRender & _a & {
	parameter: values: externalMysql: password: "x"
	expect: error: =~"values.externalMysql.password would put a credential"
}

"refuses the chart's own databases": test.#AddonRender & _a & {
	parameter: values: mysql: enable: true
	expect: error: =~"values.mysql.enable would run the chart's own mysql"
}

"refuses the chart's own redis": test.#AddonRender & _a & {
	parameter: values: redis: enable: true
	expect: error: =~"values.redis.enable would run the chart's own redis"
}

"refuses the chart's own postgres": test.#AddonRender & _a & {
	parameter: values: postgres: enable: true
	expect: error: =~"values.postgres.enable would run the chart's own postgres"
}

"refuses the injector": test.#AddonRender & _a & {
	parameter: values: injector: enable: true
	expect: error: =~"values.injector.enable would mount the node's Dragonfly socket"
}

"refuses the proxy off loopback": test.#AddonRender & _a & {
	parameter: values: client: config: proxy: server: ip: "0.0.0.0"
	expect: error: =~"values.client.config.proxy.server.ip 0.0.0.0 would open the client's proxy"
}

"accepts the proxy on loopback in values": test.#AddonRender & _a & {
	parameter: values: client: config: proxy: server: ip: "127.0.0.1"
	expect: components: dragonfly: properties: values: client: config: proxy: server: ip: "127.0.0.1"
}

"refuses an Ingress for the console": test.#AddonRender & _a & {
	parameter: values: manager: ingress: enable: true
	expect: error: =~"values.manager.ingress.enable would publish the console"
}

"refuses a published Service for the console": test.#AddonRender & _a & {
	parameter: values: manager: service: type: "NodePort"
	expect: error: =~"values.manager.service.type NodePort would publish the console"
}

"refuses managed to p2p on a running install": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: mode: "managed"
	parameter: mode: "p2p"
	expect: error: =~"mode can't change from managed to p2p"
}

"allows p2p to managed": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: mode: "p2p"
	parameter: mode: "managed"
	expect: components: dragonfly: properties: values: manager: enable: true
}

"refuses restartRuntime with runtime none": test.#AddonRender & _p2p & {
	parameter: {runtime: "none", restartRuntime: true}
	expect: error: =~"restartRuntime restarts containerd after configuring it"
}

"refuses allRegistries with runtime none": test.#AddonRender & _p2p & {
	parameter: {runtime: "none", allRegistries: true}
	expect: error: =~"allRegistries configures containerd for every registry"
}

"refuses a low water mark at or above the high one": test.#AddonRender & _p2p & {
	parameter: clientCache: {diskHighPercent: 70, diskLowPercent: 70}
	expect: error: =~"clientCache.diskLowPercent 70 must be below diskHighPercent 70"
}

"refuses an empty registry list": test.#AddonRender & _p2p & {
	parameter: registries: []
	expect: error: =~"registries is empty"
}

"refuses a registry listed twice": test.#AddonRender & _p2p & {
	parameter: registries: ["ghcr.io", "ghcr.io"]
	expect: error: =~"registries lists ghcr.io twice"
}

"refuses a config path that isn't a toml file": test.#AddonRender & _p2p & {
	parameter: containerdConfig: "/etc/containerd"
	expect: error: =~"/etc/containerd"
}

// --- installers and version ---

"chartInstall false: the definitions alone": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: application: spec: components: [{name: =~"^dragonfly(-namespace|-config|-database|-cache|-secrets-.*)?$"}] @contains() @not()
	expect: components: "crate-dragonfly": _preheatLine
	expect: plan: {
		scenarios: {managed: false, preheat: true}
		dependencies: [{name: "cloudnative-pg" | "valkey"}] @contains() @not()
	}
}

"installWith flux: a HelmRelease, after the addon's own pieces": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	expect: components: dragonfly: {
		type: "k8s-objects"
		dependsOn: ["dragonfly-namespace", "dragonfly-config", "dragonfly-secrets-access", =~"^dragonfly-secrets-", "dragonfly-database", "dragonfly-cache"] @exact()
		properties: objects: [{kind: "HelmRepository"}, {kind: "HelmRelease", spec: {releaseName: "dragonfly", targetNamespace: "dragonfly-system"}}] @contains()
	}
}

"installWith argo: an Argo CD Application": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	expect: components: dragonfly: properties: objects: [{kind: "Application", spec: {source: {chart: "dragonfly", targetRevision: "1.11.3"}, destination: namespace: "dragonfly-system"}}] @contains()
}

"a version range within major 1": test.#AddonRender & _a & {
	parameter: version: "^1.11.3"
	expect: components: dragonfly: properties: chart: version: "^1.11.3"
}

"refuses a version below 1.11.0": test.#AddonRender & _a & {
	parameter: version: "1.10.4"
	expect: error: =~"version 1.10.4 is older than 1.11.0"
}

"refuses major 2": test.#AddonRender & _a & {
	parameter: version: "2.0.0"
	expect: error: =~"version 2.0.0 is major 2"
}

"refuses a range spanning majors": test.#AddonRender & _a & {
	parameter: version: ">=1.11.0 <3"
	expect: error: =~"spans more than one major"
}

"several clusters, one install each": test.#AddonRender & _a & {
	parameter: clusters: ["local", "edge"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-dragonfly", properties: clusters: ["local", "edge"]}] @contains()
}

"hub only by default": test.#AddonRender & _a & {
	expect: application: spec: policies: [{type: "topology", name: "deploy-dragonfly", properties: {clusters: ["local"]} @exact()}] @contains()
}

"guards, deploys in one step, then waits for every peer, then the crate": test.#AddonRender & _a & {
	expect: application: spec: workflow: {
		steps: [
			{name: "install-owners"},
			{name: "guard"},
			{name: "guard-clean-up"},
			{name: "deploy", properties: policies: ["deploy-dragonfly", "dragonfly-install"]},
			{name: "verify"},
			{name: "verify-clean-up"},
			{name: "crate-dragonfly"},
		] @exact()
	}
}

"the deploy override selects the addon's own pieces and the chart": test.#AddonRender & _a & {
	expect: application: spec: policies: [{
		type: "override"
		name: "dragonfly-install"
		properties: selector: ["dragonfly-namespace", "dragonfly-config", "dragonfly-secrets-access", =~"^dragonfly-secrets-[0-9a-f]{10}$", "dragonfly-database", "dragonfly-cache", "dragonfly"] @exact()
	}] @contains()
}

// KubeVela's pre-dispatch dry run refuses a namespaced object whose Namespace the same component creates.
"the Namespace is a component of its own, and the rest of the addon's objects wait for it": test.#AddonRender & _a & {
	expect: components: {
		"dragonfly-namespace": properties: objects: [{kind: "Namespace"}] @exact()
		"dragonfly-config": {
			dependsOn: ["dragonfly-namespace"] @exact()
			properties: objects: [{kind: "ConfigMap"}, {kind: "NetworkPolicy"}] @exact()
		}
	}
}

"p2p's config holds dfinit's ConfigMap alone": test.#AddonRender & _p2p & {
	expect: components: "dragonfly-config": properties: objects: [{kind: "ConfigMap"}] @exact()
}

"no config component with nothing in it": test.#AddonRender & _p2p & {
	parameter: runtime: "none"
	expect: components: "dragonfly-config"?: _|_
}

// The chart's seed peers ask for 8 CPUs and 16Gi each, which few nodes have to spare.
"seed peers ask for 500m and 1Gi, at most 4 CPUs and 8Gi": test.#AddonRender & _p2p & {
	expect: components: dragonfly: properties: values: seedClient: resources: {
		requests: {cpu: "500m", memory: "1Gi"} @exact()
		limits: {cpu: "4", memory: "8Gi"} @exact()
	} @exact()
}

"seed peers' resources of your own": test.#AddonRender & _p2p & {
	parameter: seedPeers: resources: {requests: {cpu: "8", memory: "16Gi"}, limits: {memory: "16Gi"}}
	expect: components: dragonfly: properties: values: seedClient: resources: {
		requests: {cpu: "8", memory: "16Gi"} @exact()
		limits: {memory: "16Gi"} @exact()
	} @exact()
}

// KubeVela records only the parameters typed, so a managed install left at the default records no mode.
"refuses p2p after a managed install that took the default": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: containerdConfig: _k3s
	parameter: mode: "p2p"
	expect: error: =~"mode can't change from managed to p2p"
}

"a first install in p2p is no change of mode": test.#AddonRender & _p2p & {
	expect: components: dragonfly: properties: values: manager: enable: false
}

// The trait's Job must run, and succeed, before KubeVela applies the component.
"the preheat-images trait runs before the component": test.#AddonRender & _a & {
	expect: components: "crate-dragonfly": properties: objects: [{
		spec: components: [{properties: objects: [{
			metadata: name: "dragonfly-v1alpha1-preheat-images"
			spec: stage: "PreDispatch"
		}, {}]}]
	}]
}

// A plain helm install --create-namespace leaves dragonfly-system owned by no Application.
"takes over the dragonfly-system Namespace a plain Helm install made": test.#AddonRender & _a & {
	expect: application: spec: policies: [{
		type: "take-over"
		properties: rules: [{selector: {componentNames: ["dragonfly-namespace"], resourceTypes: ["Namespace"]} @exact()}] @exact()
	}] @contains()
}

"takes over no Namespace without the chart install": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: application: spec: policies: [{properties: rules: [{selector: componentNames: ["dragonfly-namespace"]}]}] @contains() @not()
}
