package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"list"
	"strings"
)

// Dragonfly from its chart, released as dragonfly in dragonfly-system: a scheduler, seed peers and a client
// (dfdaemon) on every node, and in managed mode the manager, whose console and open API preheat images and files.
//
//   guard ◄ dragonfly-namespace ◄ (managed) dragonfly-secrets-access ◄ dragonfly-secrets-<hash> ◄ dragonfly-cache
//                                           (managed) dragonfly-database
//           every one of them ◄ dragonfly (the chart) ◄ verify (every peer ready)
//
// Each node's pulls reach the client through containerd's hosts.toml, which an init container writes for the
// registries listed, under the config_path containerd's config.toml names. It never restarts the runtime unless
// restartRuntime is set: then the chart's own dfinit and its restart container run instead.
//
// Managed mode keeps the manager's state in a CloudNativePG cluster and a Valkey, from the addons of those names. Each
// password, the console's root password, the manager's JWT key and the token preheating signs in with are generated
// into Secrets by a Job, and every Dragonfly process reads them from its environment by reference, so none passes
// through the chart's values, its ConfigMaps or KubeVela's records.

_topology:  "deploy-dragonfly"
_namespace: "dragonfly-system"
_release:   "dragonfly"
_managed:   parameter.mode == "managed"
_clusters: [if parameter.clusters != _|_ if len(parameter.clusters) > 0 {parameter.clusters}, ["local"]][0]
_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, "docker.io"][0]

// The client's proxy, where containerd sends the pulls. On the host's network, so loopback keeps it to the node.
_proxy: "http://127.0.0.1:4001"

// Pinned by digest: the chart's init containers run busybox:latest and dfinit by tag.
_busybox: {registry: _registry, repository: "library/busybox", tag: "1.37.0", digest: "sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028"}
_dfinitImage: {registry: _registry, repository: "dragonflyoss/dfinit", tag: "v1.5.16", digest: "sha256:b86c82c23b46cf159c6febc19d0f3191b41fde5ced8ca19c46e148c51f097ad4"}
_kubectl: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"

// The Secrets managed mode reads, each by reference.
_cacheNamespace: [if _managed {parameter.managed.cache.namespace}, "valkey"][0]
_console: [
	if _managed if parameter.console.rootPasswordSecret != _|_ {parameter.console.rootPasswordSecret},
	{name: "dragonfly-console", key: "password"},
][0]
_generatedConsole: !_managed || parameter.console.rootPasswordSecret == _|_
_db: {host: "dragonfly-db-rw.\(_namespace).svc", user: "dragonfly", database: "manager", secret: "dragonfly-db-app", ca: "dragonfly-db-ca"}
_cache: {name: "dragonfly-cache", host: "dragonfly-cache.\(_cacheNamespace).svc:6379"}

// containerd's registry hosts, as dfinit writes them: docker.io's server is Docker Hub's index.
_hosts: [for r in parameter.registries {
	hostNamespace: r
	serverAddr: [if r == "docker.io" {"https://index.docker.io"}, "https://\(r)"][0]
	capabilities: ["pull", "resolve"]
}]
_configDir: strings.Join(list.Slice(strings.Split(parameter.containerdConfig, "/"), 0, len(strings.Split(parameter.containerdConfig, "/"))-1), "/")
_dfinitConfig: {
	proxy: addr: _proxy
	containerRuntime: containerd: {
		configPath:         parameter.containerdConfig
		proxyAllRegistries: parameter.allRegistries
		registries:         _hosts
	}
}
_ownDfinit:   parameter.runtime == "containerd" && !parameter.restartRuntime
_chartDfinit: parameter.runtime == "containerd" && parameter.restartRuntime

// What a user may not set through values: a password or key would be recorded in the Application, the chart's
// ConfigMaps and the ResourceTracker as written, and the rest open what the addon keeps closed.
let V = [if parameter.values != _|_ {parameter.values}, {}][0]
// Each credential the chart would read from values, as the path to it and the value set there, "" when unset.
_secrets: [
	{path: "mysql.auth.password", value: [if V.mysql.auth.password != _|_ {V.mysql.auth.password}, ""][0]},
	{path: "mysql.auth.rootPassword", value: [if V.mysql.auth.rootPassword != _|_ {V.mysql.auth.rootPassword}, ""][0]},
	{path: "postgres.auth.password", value: [if V.postgres.auth.password != _|_ {V.postgres.auth.password}, ""][0]},
	{path: "redis.auth.aclUsers.default.password", value: [if V.redis.auth.aclUsers.default.password != _|_ {V.redis.auth.aclUsers.default.password}, ""][0]},
	{path: "externalMysql.password", value: [if V.externalMysql.password != _|_ {V.externalMysql.password}, ""][0]},
	{path: "externalPostgres.password", value: [if V.externalPostgres.password != _|_ {V.externalPostgres.password}, ""][0]},
	{path: "externalRedis.password", value: [if V.externalRedis.password != _|_ {V.externalRedis.password}, ""][0]},
	{path: "externalRedis.sentinelPassword", value: [if V.externalRedis.sentinelPassword != _|_ {V.externalRedis.sentinelPassword}, ""][0]},
	{path: "manager.config.auth.jwt.key", value: [if V.manager.config.auth.jwt.key != _|_ {V.manager.config.auth.jwt.key}, ""][0]},
]
_valueProblems: [
	for x in _secrets if x.value != "" {
		"values.\(x.path) would put a credential in the Application and the chart's ConfigMaps: the addon generates it into a Secret, read by reference"
	},
	for k in ["mysql", "postgres", "redis"] if V[k] != _|_ if V[k].enable != _|_ if V[k].enable == true {
		"values.\(k).enable would run the chart's own \(k), with its password in values: managed mode keeps the manager's state in the cloudnative-pg and valkey addons"
	},
	if V.injector != _|_ if V.injector.enable != _|_ if V.injector.enable == true {
		"values.injector.enable would mount the node's Dragonfly socket into every pod in the cluster through a webhook: leave it off"
	},
	if V.client != _|_ if V.client.config != _|_ if V.client.config.proxy != _|_ if V.client.config.proxy.server != _|_ if V.client.config.proxy.server.ip != _|_ if V.client.config.proxy.server.ip != "127.0.0.1" {
		"values.client.config.proxy.server.ip \(V.client.config.proxy.server.ip) would open the client's proxy, on each node's host network, to anything that reaches the node: it stays on 127.0.0.1"
	},
	if V.manager != _|_ if V.manager.ingress != _|_ if V.manager.ingress.enable != _|_ if V.manager.ingress.enable == true {
		"values.manager.ingress.enable would publish the console and its open sign-up outside the cluster: reach it with kubectl port-forward"
	},
	if V.manager != _|_ if V.manager.service != _|_ if V.manager.service.type != _|_ if V.manager.service.type != "ClusterIP" {
		"values.manager.service.type \(V.manager.service.type) would publish the console and its open sign-up outside the cluster: reach it with kubectl port-forward"
	},
]

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
let Previous = [if context.addon.previousParameters != _|_ {context.addon.previousParameters}, {}][0]
// KubeVela records only the parameters typed, so an install with no mode recorded took the default, managed.
let Installed = context.addon.previousParameters != _|_ || context.addon.previousVersion != _|_
let PreviousMode = [if Previous.mode != _|_ {Previous.mode}, if Installed {"managed"}, ""][0]
_problems: [
	if PreviousMode == "managed" if parameter.mode == "p2p" {
		"mode can't change from managed to p2p on a running install: the manager's database, its console users, tokens and preheat history would go with it. Disable the addon and enable it again with mode p2p"
	},
	if parameter.runtime == "none" if parameter.restartRuntime {
		"restartRuntime restarts containerd after configuring it, and runtime none leaves the nodes alone: set runtime containerd, or leave restartRuntime out"
	},
	if parameter.runtime == "none" if parameter.allRegistries {
		"allRegistries configures containerd for every registry, and runtime none leaves the nodes alone: set runtime containerd, or leave allRegistries out"
	},
	if parameter.clientCache.diskLowPercent >= parameter.clientCache.diskHighPercent {
		"clientCache.diskLowPercent \(parameter.clientCache.diskLowPercent) must be below diskHighPercent \(parameter.clientCache.diskHighPercent): the client deletes from the high mark down to the low one"
	},
	if parameter.runtime == "containerd" if len(parameter.registries) == 0 if !parameter.allRegistries {
		"registries is empty, so containerd would send no pull through Dragonfly: list a registry, set allRegistries, or set runtime none"
	},
	for i, r in parameter.registries if list.Contains(list.Slice(parameter.registries, 0, i), r) {
		"registries lists \(r) twice"
	},
	for p in _valueProblems {p},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

let Pull = [if parameter.imagePullSecrets != _|_ {[for n in parameter.imagePullSecrets {name: n}]}, []][0]
let Control = {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}
let Env = {
	from: {name: string, secret: string, key: string}
	out: {name: from.name, valueFrom: secretKeyRef: {name: from.secret, key: from.key}}
}
let CachePassword = {secret: _cache.name, key: "password"}
let Metrics = {
	serviceMonitor: enable: *parameter.monitoring | _
	prometheusRule: enable: *parameter.monitoring | _
}

_values: {
	global: {
		imageRegistry: *_registry | _
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *Pull | _}
		if parameter.seedPeers.storageClass != _|_ {storageClass: *parameter.seedPeers.storageClass | _}
	}
	// Off whatever the mode: their passwords would be values, and the cloudnative-pg and valkey addons serve both.
	mysql: enable:    false
	postgres: enable: false
	redis: enable:    false
	// Mounts the node's socket into every pod a webhook admits.
	injector: enable: false

	manager: {
		enable: _managed
		if _managed {
			replicas: *parameter.managed.replicas | _
			initContainer: image: *_busybox | _
			// The console is reached by port-forward alone: its sign-up is open to anyone who reaches it.
			service: type: "ClusterIP"
			ingress: enable: false
			// Blank here and read from the environment: the chart would render it into the manager's ConfigMap.
			config: auth: jwt: key: ""
			extraEnvVars: [
				(Env & {from: {name: "MANAGER_DATABASE_POSTGRES_PASSWORD", secret: _db.secret, key: "password"}}).out,
				(Env & {from: {name: "MANAGER_DATABASE_REDIS_PASSWORD"} & CachePassword}).out,
				(Env & {from: {name: "MANAGER_AUTH_JWT_KEY", secret: "dragonfly-jwt", key: "key"}}).out,
				(Env & {from: {name: "DRAGONFLY_INITIAL_ROOT_PASSWORD", secret: _console.name, key: _console.key}}).out,
				(Env & {from: {name: "DRAGONFLY_PAT", secret: "dragonfly-pat", key: "token"}}).out,
				// The database's certificate, checked against CloudNativePG's CA and the host name.
				{name: "PGSSLROOTCERT", value: "/etc/dragonfly/db-ca/ca.crt"},
			]
			extraVolumes: [
				{name: "logs", emptyDir: {}},
				{name: "db-ca", secret: {secretName: _db.ca, items: [{key: "ca.crt", path: "ca.crt"}]}},
			]
			extraVolumeMounts: [
				{name: "logs", mountPath: "/var/log/dragonfly/manager"},
				{name: "db-ca", mountPath: "/etc/dragonfly/db-ca", readOnly: true},
			]
			metrics: Metrics
			Control
		}
	}
	if _managed {
		externalPostgres: {
			host:     _db.host
			port:     5432
			username: _db.user
			password: ""
			database: _db.database
			sslMode:  "verify-full"
		}
		externalRedis: {
			addrs: [_cache.host]
			password: ""
		}
	}

	scheduler: {
		replicas: *parameter.scheduler.replicas | _
		initContainer: image: *_busybox | _
		if _managed {
			extraEnvVars: [
				(Env & {from: {name: "SCHEDULER_DATABASE_REDIS_PASSWORD"} & CachePassword}).out,
				(Env & {from: {name: "SCHEDULER_JOB_REDIS_PASSWORD"} & CachePassword}).out,
			]
		}
		metrics: Metrics
		Control
	}

	seedClient: {
		replicas: *parameter.seedPeers.replicas | _
		resources: *[
			if parameter.seedPeers.resources != _|_ {parameter.seedPeers.resources},
			{requests: {cpu: "500m", memory: "1Gi"}, limits: {cpu: "4", memory: "8Gi"}},
		][0] | _
		initContainer: image: *_busybox | _
		persistence: {
			size: *parameter.seedPeers.cacheSize | _
			if parameter.seedPeers.storageClass != _|_ {storageClass: *parameter.seedPeers.storageClass | _}
		}
		metrics: Metrics
		Control
	}

	client: {
		initContainer: image: *_busybox | _
		config: {
			proxy: server: ip: "127.0.0.1"
			gc: policy: {
				diskHighThresholdPercent: *parameter.clientCache.diskHighPercent | _
				diskLowThresholdPercent:  *parameter.clientCache.diskLowPercent | _
			}
		}
		dfinit: {
			enable: _chartDfinit
			if _chartDfinit {
				image: *_dfinitImage | _
				config: *_dfinitConfig | _
			}
		}
		if _ownDfinit {
			// The chart's default volumes, kept, then dfinit's: its config, containerd's config directory, and over it
			// config.toml itself, read-only, so dfinit can write hosts.toml but never the runtime's own config.
			extraVolumes: [
				{name: "storage", emptyDir: {}},
				{name: "logs", emptyDir: {}},
				{name: "dragonfly-dfinit", configMap: name: "dragonfly-dfinit"},
				{name: "containerd-config-dir", hostPath: {path: _configDir, type: "Directory"}},
				{name: "containerd-config", hostPath: {path: parameter.containerdConfig, type: "File"}},
			]
			extraInitContainers: [{
				name:            "dfinit"
				image:           "\(_dfinitImage.registry)/\(_dfinitImage.repository):\(_dfinitImage.tag)@\(_dfinitImage.digest)"
				imagePullPolicy: "IfNotPresent"
				command: ["/bin/sh", "-c", """
					if /usr/local/bin/dfinit --config /etc/dragonfly/dfinit.yaml --console; then exit 0; fi
					echo "dfinit could not point containerd at Dragonfly on this node: containerd's \(parameter.containerdConfig) names no registry config_path, or isn't there. The node is left as it is. Set its config_path, or set restartRuntime to let the addon set it and restart containerd" >&2
					exit 1
					"""]
				volumeMounts: [
					{name: "dragonfly-dfinit", mountPath: "/etc/dragonfly"},
					{name: "containerd-config-dir", mountPath: _configDir},
					{name: "containerd-config", mountPath: parameter.containerdConfig, readOnly: true},
				]
			}]
		}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeTolerations != _|_ {tolerations: *parameter.nodeTolerations | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		metrics: Metrics
	}
}

// The Namespace, at the Pod Security level the client's host access needs. On its own: KubeVela's pre-dispatch dry
// run refuses a namespaced object whose Namespace the same component creates.
_base: {
	name: "dragonfly-namespace"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "Namespace"
		metadata: {
			name: _namespace
			labels: {
				"pod-security.kubernetes.io/enforce": "privileged"
				"pod-security.kubernetes.io/warn":    "privileged"
			}
		}
	}]
}

// dfinit's config, and the policy keeping the manager's REST port, where sign-up is open, to KubeVela and the
// namespaces allowed to preheat.
_configObjects: [if _ownDfinit {
	apiVersion: "v1"
	kind:       "ConfigMap"
	metadata: {name: "dragonfly-dfinit", namespace: _namespace}
	data: "dfinit.yaml": json.Marshal(_dfinitConfig)
}, if _managed {
	apiVersion: "networking.k8s.io/v1"
	kind:       "NetworkPolicy"
	metadata: {name: "dragonfly-manager-rest", namespace: _namespace}
	spec: {
		podSelector: matchLabels: {app: _release, component: "manager"}
		policyTypes: ["Ingress"]
		ingress: [{
			// The console and the open API.
			ports: [{port: 8080, protocol: "TCP"}]
			from: [
				{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "vela-system"},
				{namespaceSelector: matchLabels: "dragonfly.oam.dev/preheat": "true"},
			]
		}, {
			// gRPC for the schedulers and peers, on the hosts' network too, and metrics.
			ports: [{port: 65003, protocol: "TCP"}, {port: 8000, protocol: "TCP"}]
		}]
	}
}]
_config: {
	name: "dragonfly-config"
	type: "k8s-objects"
	dependsOn: [_base.name]
	properties: objects: _configObjects
}

// _secrets generates what managed mode reads, each once, into the namespace that reads it, owned by a Role there that
// the addon makes, so each goes when the addon does. A Secret already there is kept as it is.
let SecretNames = [
	{ns: _namespace, names: [if _generatedConsole {"dragonfly-console"}, "dragonfly-jwt", "dragonfly-pat", _cache.name]},
	{ns: _cacheNamespace, names: [_cache.name]},
	{ns: "vela-system", names: ["dragonfly-preheat"]},
]
_secretsAccess: {
	name: "dragonfly-secrets-access"
	type: "k8s-objects"
	dependsOn: [_base.name]
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ServiceAccount"
		metadata: {name: "dragonfly-secrets", namespace: "vela-system"}
	}, for n in SecretNames let ns = n.ns let names = n.names for o in [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: "dragonfly-secrets", namespace: ns}
		rules: [
			{apiGroups: [""], resources: ["secrets"], resourceNames: names, verbs: ["get"]},
			// RBAC can't narrow create to a name.
			{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: ["dragonfly-secrets"], verbs: ["get"]},
		]
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: "dragonfly-secrets", namespace: ns}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "dragonfly-secrets"}
		subjects: [{kind: "ServiceAccount", name: "dragonfly-secrets", namespace: "vela-system"}]
	}] {o}]
}
let SecretsScript = """
	set -eu
	# value NS NAME KEY: prints the base64 of a Secret's key, or nothing.
	value() { kubectl get secret "$2" -n "$1" -o "jsonpath={.data.$3}" 2>/dev/null || true; }
	# put NS NAME KEY B64: makes the Secret, owned by the Role dragonfly-secrets there, unless it exists.
	put() {
		if kubectl get secret "$2" -n "$1" >/dev/null 2>&1; then echo "$1/$2 is there: kept"; return; fi
		uid=$(kubectl get role dragonfly-secrets -n "$1" -o jsonpath='{.metadata.uid}')
		printf '{"apiVersion":"v1","kind":"Secret","type":"Opaque","metadata":{"name":"%s","namespace":"%s","labels":{"addons.oam.dev/generated-by":"dragonfly"},"ownerReferences":[{"apiVersion":"rbac.authorization.k8s.io/v1","kind":"Role","name":"dragonfly-secrets","uid":"%s"}]},"data":{"%s":"%s"}}' \\
			"$2" "$1" "$uid" "$3" "$4" | kubectl create -f - >/dev/null
		echo "generated $1/$2"
	}
	b64() { base64 | tr -d '\\n'; }
	random() { head -c 64 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c "$1"; }
	if [ "$CONSOLE" = generate ]; then put "$NAMESPACE" dragonfly-console password "$(random 20 | b64)"; fi
	put "$NAMESPACE" dragonfly-jwt key "$(head -c 32 /dev/urandom | b64 | b64)"
	# The token preheating signs in with: the manager seeds it from dragonfly-pat at its first start, and the preheat
	# step and trait send it from dragonfly-preheat, as the Authorization header.
	token=$(value "$NAMESPACE" dragonfly-pat token)
	[ -n "$token" ] || token=$(random 40 | b64)
	put "$NAMESPACE" dragonfly-pat token "$token"
	put vela-system dragonfly-preheat authorization "$(printf 'Bearer %s' "$(printf '%s' "$token" | base64 -d)" | b64)"
	# One password, in the Valkey's namespace and in the namespace that reads it.
	cache=$(value "$NAMESPACE" dragonfly-cache password)
	[ -n "$cache" ] || cache=$(value "$CACHE_NAMESPACE" dragonfly-cache password)
	[ -n "$cache" ] || cache=$(random 32 | b64)
	put "$CACHE_NAMESPACE" dragonfly-cache password "$cache"
	put "$NAMESPACE" dragonfly-cache password "$cache"
	"""
let SecretsJob = {
	type: "task"
	dependsOn: [_secretsAccess.name]
	properties: {
		image:   _kubectl
		restart: "OnFailure"
		cmd: ["sh", "-c", SecretsScript]
		env: [
			{name: "HOME", value: "/tmp"},
			{name: "NAMESPACE", value: _namespace},
			{name: "CACHE_NAMESPACE", value: _cacheNamespace},
			{name: "CONSOLE", value: [if _generatedConsole {"generate"}, "given"][0]},
		]
	}
	traits: [{type: "service-account", properties: name: "dragonfly-secrets"}, {
		type: "json-patch"
		properties: operations: [
			{op: "add", path: "/spec/backoffLimit", value: 1000},
			{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
			{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
				allowPrivilegeEscalation: false
				readOnlyRootFilesystem:   true
				capabilities: drop: ["ALL"]
			}},
			{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
			{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
			{op: "add", path: "/metadata/finalizers", value: ["foregroundDeletion"]},
		]
	}]
}
// A Job's pod template can't change, so another script or console Secret is another Job.
_secretsJob: SecretsJob & {name: "dragonfly-secrets-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(SecretsJob))), 0, 10))"}

_database: {
	name: "dragonfly-database"
	type: "k8s-objects"
	dependsOn: [_base.name]
	properties: objects: [{
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "Cluster"
		metadata: {name: "dragonfly-db", namespace: _namespace}
		spec: {
			instances: parameter.managed.database.instances
			storage: {
				size: parameter.managed.database.size
				if parameter.managed.database.storageClass != _|_ {storageClass: parameter.managed.database.storageClass}
			}
			bootstrap: initdb: {database: _db.database, owner: _db.user}
		}
	}]
}
_cacheServer: {
	name: "dragonfly-cache"
	type: "k8s-objects"
	dependsOn: [_secretsJob.name]
	properties: objects: [{
		apiVersion: "hyperspike.io/v1"
		kind:       "Valkey"
		metadata: {name: _cache.name, namespace: _cacheNamespace}
		spec: {
			image: [if parameter.imageRegistry != _|_ {"\(_registry)/hyperspike/valkey:9.2.1"}, "ghcr.io/hyperspike/valkey:9.2.1"][0]
			standalone:    true
			replicas:      0
			anonymousAuth: false
			servicePassword: {name: _cache.name, key: "password"}
			persistence: mode: "none"
			emptyDir: {}
			networkPolicy: {
				enabled: true
				type:    "Kubernetes"
				clients: [{podSelector: {}}, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": _namespace}]
			}
		}
	}]
}

_own: [
	if parameter.chartInstall {_base},
	if parameter.chartInstall if len(_configObjects) > 0 {_config},
	if parameter.chartInstall && _managed {_secretsAccess},
	if parameter.chartInstall && _managed {_secretsJob},
	if parameter.chartInstall && _managed {_database},
	if parameter.chartInstall && _managed {_cacheServer},
]

_install: {
	name:      "dragonfly"
	namespace: "dragonfly-system"
	chart: {
		source:  "dragonfly"
		repoURL: "https://dragonflyoss.github.io/helm-charts"
		version: parameter.version
		// 1.11 is the first chart whose values this addon maps, and whose client reads its config from the environment.
		minVersion: "1.11.0"
		majors: [1]
	}
	values:      _values
	chartsAfter: [for c in _own {c.name}]
	topologies: [_topology]
	if !_migrate.run {
		deploySteps: [for s in _migrate.guardSteps {s},
			{name: "deploy", type: "deploy", properties: policies: [_topology, "dragonfly-install"]},
		]
	}
	// The verify Job then waits for every peer.
	ready: after: [for s in _migrate.verifySteps {s}]
}

_migrate: {
	topology: _topology
	// No earlier version of this addon exists, so no upgrade migrates anything.
	from: major: 0
	access: []
	// existing-install lists DaemonSets, StatefulSets and Deployments in every namespace, for a Dragonfly under any name.
	guard: {
		access: [{apiGroups: ["apps"], resources: ["daemonsets", "statefulsets", "deployments"], verbs: ["list"]}]
		context: {releaseNamespace: _namespace, release: _release}
	}
	// peers-ready reads the client, scheduler, seed peers and manager by name, and lists the client's pods for the node
	// whose init container is stuck.
	verify: {
		access: [
			{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: ["dragonfly-client"], verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["statefulsets"], resourceNames: ["dragonfly-scheduler", "dragonfly-seed-client"], verbs: ["get"]},
			if _managed {apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["dragonfly-manager"], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		]
		context: {namespace: _namespace, managed: _managed}
	}
	deploy: [for c in _install.components {c.name}, for c in _own {c.name}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _own {c},
			for c in _install.components {c},
			for c in _migrate.components {c},
		]
		policies: [
			for p in _install.policies {p},
			for p in _migrate.policies {p},
			{
				type: "topology"
				name: _topology
				properties: clusters: _clusters
			},
			if parameter.chartInstall {
				type: "override"
				name: "dragonfly-install"
				properties: selector: [for c in _own {c.name}, for c in _install.components {c.name}]
			},
			// A plain helm install --create-namespace leaves the namespace owned by no Application; the guard has
			// already refused any other installer's.
			if parameter.chartInstall {
				type: "take-over"
				name: "dragonfly-namespace-take-over"
				properties: rules: [{selector: {componentNames: [_base.name], resourceTypes: ["Namespace"]}}]
			},
			if parameter.chartInstall && _managed {
				// Deleting a Job orphans its pods unless told otherwise. By type: the Job being replaced is an
				// earlier version's.
				type: "garbage-collect"
				name: "dragonfly-secrets-clean-up"
				properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
			},
		]
	}
}
