package main

import "strings"

// The chart names its objects after the release, or the release alone when it holds "loki".
_release: [if parameter.releaseName != _|_ {parameter.releaseName}, "loki"][0]
_fullname: [if strings.Contains(_release, "loki") {_release}, "\(_release)-loki"][0]
_internal: "http://\(_fullname).\(parameter.namespace):3100"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_store: [if parameter.objectStorage != _|_ {"s3"}, "filesystem"][0]

// With auth off every stream is the tenant fake, and Loki's local rule store reads <directory>/<tenant>/.
_rulesDir: "/rules"
_rulerRole: "\(parameter.namespace)-\(_fullname)-rules"

// What the chart applies beside Loki, in its namespace and with its lifecycle.
_chartObjects: [
	// The rules sidecar reads ConfigMaps alone. The chart's own ClusterRole would add every Secret in the cluster.
	if parameter.rules {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: _rulerRole
		rules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "watch", "list"]}]
	},
	if parameter.grafanaDatasource {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name: "\(_fullname)-grafana-datasource"
			labels: "grafana_datasource": "1"
		}
		data: "loki.yaml": """
			apiVersion: 1
			datasources:
			  - name: Loki
			    uid: loki
			    type: loki
			    access: proxy
			    url: \(_internal)
			"""
	},
]

_s3: {
	if parameter.objectStorage != _|_ {
		let O = parameter.objectStorage
		bucketnames: O.bucket
		if O.endpoint != _|_ {endpoint: O.endpoint}
		if O.region != _|_ {region: O.region}
		if O.region == _|_ if O.endpoint != _|_ {region: "us-east-1"}
		s3forcepathstyle: [if O.pathStyle != _|_ {O.pathStyle}, O.endpoint != _|_][0]
		insecure: O.insecure
	}
}

_env: [
	if parameter.objectStorage != _|_ if parameter.objectStorage.secretRef != _|_ {
		name: "AWS_ACCESS_KEY_ID"
		valueFrom: secretKeyRef: {name: parameter.objectStorage.secretRef.name, key: parameter.objectStorage.secretRef.accessKeyIdKey}
	},
	if parameter.objectStorage != _|_ if parameter.objectStorage.secretRef != _|_ {
		name: "AWS_SECRET_ACCESS_KEY"
		valueFrom: secretKeyRef: {name: parameter.objectStorage.secretRef.name, key: parameter.objectStorage.secretRef.secretAccessKeyKey}
	},
]

_retentionStreams: [
	for n in *parameter.retention.namespaces | [] {
		selector: "{\(parameter.retention.namespaceLabel)=\"\(n.namespace)\"}"
		priority: 1
		period:   n.period
	},
	for s in *parameter.retention.streams | [] {
		selector: s.selector
		priority: s.priority
		period:   s.period
	},
]

_install: {
	name:      "loki"
	namespace: parameter.namespace
	chart: {
		source:  "loki"
		repoURL: "https://grafana-community.github.io/helm-charts"
		version: parameter.version
		// The first chart whose gateway stops routing Loki's tenant-blind admin endpoints, and the values below are
		// checked from there.
		minVersion: "22.0.0"
	}
	// The chart ships no CRDs.
	keepCRDs: false
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// One process running every target: simple scalable goes in Loki 4, and distributed is beyond this addon.
		deploymentMode: *"Monolithic" | _
		read: replicas:    *0 | _
		write: replicas:   *0 | _
		backend: replicas: *0 | _
		loki: {
			// One tenant, fake, as every earlier install.
			auth_enabled: *false | _
			image: pullPolicy: *parameter.imagePullPolicy | _
			commonConfig: replication_factor: *[if parameter.replicas >= 3 {3}, 1][0] | _
			storage: {
				type: *_store | _
				if parameter.objectStorage != _|_ {
					bucketNames: {chunks: *parameter.objectStorage.bucket | _, ruler: *parameter.objectStorage.bucket | _}
					s3: {
						if parameter.objectStorage.endpoint != _|_ {endpoint: *parameter.objectStorage.endpoint | _}
						if _s3.region != _|_ {region: *_s3.region | _}
						s3ForcePathStyle: *_s3.s3forcepathstyle | _
						insecure:         *_s3.insecure | _
					}
				}
			}
			schemaConfig: configs: *[{
				from:         "2024-04-01"
				store:        "tsdb"
				object_store: _store
				schema:       "v13"
				index: {prefix: "index_", period: "24h"}
			}] | _
			compactor: {
				retention_enabled:    *true | _
				delete_request_store: *_store | _
			}
			limits_config: {
				retention_period: *parameter.retention.period | _
				if len(_retentionStreams) > 0 {retention_stream: *_retentionStreams | _}
			}
			if parameter.rules {
				rulerConfig: {
					storage: *{type: "local", local: directory: _rulesDir} | _
					alertmanager_url: *parameter.alertmanagerURL | _
				}
			}
		}
		singleBinary: {
			replicas: *parameter.replicas | _
			persistence: {
				enabled: *true | _
				size:    *parameter.storage | _
				if parameter.storageClassName != _|_ {storageClass: *parameter.storageClassName | _}
			}
			service: type: *[if parameter.serviceType == "" {"ClusterIP"}, parameter.serviceType][0] | _
			if len(_env) > 0 {extraEnv: *_env | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		}
		// Service loki on 3100 is where every earlier install, the file-logs trait and log agents reach Loki.
		gateway: enabled:    *false | _
		chunksCache: enabled:  *parameter.caches | _
		resultsCache: enabled: *parameter.caches | _
		lokiCanary: enabled:   *false | _
		test: enabled:         *false | _
		sidecar: {
			image: pullPolicy: *parameter.imagePullPolicy | _
			rules: {
				enabled: *parameter.rules | _
				if parameter.rules {
					searchNamespace: *"ALL" | _
					resource:        *"configmap" | _
					folder:          *"\(_rulesDir)/fake" | _
				}
			}
		}
		if parameter.rules {rbac: useExistingRole: *_rulerRole | _}
		monitoring: {
			serviceMonitor: enabled: *parameter.monitoring | _
			rules: enabled:          *parameter.monitoring | _
			alerts: enabled:         *parameter.monitoring | _
			dashboards: enabled:     *parameter.monitoring | _
		}
		if _registry != "" || parameter.priorityClassName != _|_ {
			global: {
				if _registry != "" {imageRegistry: *_registry | _}
				if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			}
		}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for s in parameter.imagePullSecrets {name: s}] | _}
		if len(_chartObjects) > 0 {extraObjects: *_chartObjects | _}
	}
}

// Addon templates take no errs, so a refusal is a conflict whose path is the message.
_problems: [
	if parameter.replicas > 1 if parameter.objectStorage == _|_ {"replicas above 1 need objectStorage: each Loki pod's volume is its own, so a second one on the filesystem would keep half the logs"},
]
if len(_problems) > 0 {
	_refuse: "\(_problems[0])": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-loki"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}]
	}
}
