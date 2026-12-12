package main

import (
	"crypto/sha256"
	"encoding/hex"
	"list"
	"strings"
)

// The chart names its objects after the release, or the release alone when it holds "loki".
_release: [if parameter.releaseName != _|_ {parameter.releaseName}, "loki"][0]
_fullname: [if strings.Contains(_release, "loki") {_release}, "\(_release)-loki"][0]
_internal: "http://\(_fullname).\(parameter.namespace):3100"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
_store: [if parameter.objectStorage != _|_ {"s3"}, "filesystem"][0]

// With auth off every stream is the tenant fake, and Loki's local rule store reads <directory>/<tenant>/.
_rulesDir: "/rules"
_rulerRole: "\(parameter.namespace)-\(_fullname)-rules"

// Kubernetes events go to Loki from Grafana Alloy, which watches the API and pushes straight to Loki, so they need
// no log agent. A ClusterRole is cluster-wide, so its name carries the namespace.
_events: "\(_fullname)-events"
_eventsRole: "\(parameter.namespace)-\(_events)"
_alloyImage: "grafana/alloy:v1.22.1@sha256:74a1164f67d9ca7aa08e2d83cbe757bfcc1347376f89b90ac41ab1b668881ee9"
// Each event keeps the namespace it happened in, copied into the label per-namespace retention selects on.
_eventsRelabel: [if parameter.retention.namespaceLabel != "namespace" {"""
	  forward_to = [loki.relabel.events.receiver]
	}

	loki.relabel "events" {
	  rule {
	    source_labels = ["namespace"]
	    target_label  = "\(parameter.retention.namespaceLabel)"
	  }
	  forward_to = [loki.write.loki.receiver]
	}
	"""}, """
	  forward_to = [loki.write.loki.receiver]
	}
	"""][0]
_eventsConfig: """
	loki.source.kubernetes_events "events" {
	  job_name   = "kubernetes-events"
	  log_format = "json"
	\(_eventsRelabel)
	loki.write "loki" {
	  endpoint {
	    url = "\(_internal)/loki/api/v1/push"
	  }
	}
	"""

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
	if parameter.events {
		apiVersion: "v1"
		kind:       "ServiceAccount"
		metadata: name: _events
	},
	if parameter.events {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: _eventsRole
		rules: [{apiGroups: [""], resources: ["events"], verbs: ["get", "list", "watch"]}]
	},
	if parameter.events {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRoleBinding"
		metadata: name: _eventsRole
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: _eventsRole}
		subjects: [{kind: "ServiceAccount", name: _events, namespace: parameter.namespace}]
	},
	if parameter.events {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: name: _events
		data: "config.alloy": _eventsConfig
	},
	if parameter.events {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: _events
		spec: {
			// One watcher, or every event lands twice.
			replicas: 1
			strategy: type: "Recreate"
			selector: matchLabels: "app.kubernetes.io/name": _events
			template: {
				metadata: {
					labels: "app.kubernetes.io/name": _events
					// A changed config restarts Alloy.
					annotations: "loki.addons.oam.dev/config": hex.Encode(sha256.Sum256(_eventsConfig))
				}
				spec: {
					serviceAccountName: _events
					securityContext: {runAsNonRoot: true, runAsUser: 473, runAsGroup: 473, fsGroup: 473, seccompProfile: type: "RuntimeDefault"}
					if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for n in parameter.imagePullSecrets {name: n}]}
					if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
					containers: [{
						name:  "alloy"
						image: [if _registry != "" {"\(_registry)/\(_alloyImage)"}, _alloyImage][0]
						args: ["run", "/etc/alloy/config.alloy", "--storage.path=/var/lib/alloy/data", "--server.http.listen-addr=0.0.0.0:12345"]
						imagePullPolicy: parameter.imagePullPolicy
						resources: requests: {cpu: "10m", memory: "64Mi"}
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
						volumeMounts: [{name: "config", mountPath: "/etc/alloy"}, {name: "data", mountPath: "/var/lib/alloy/data"}]
					}]
					volumes: [{name: "config", configMap: name: _events}, {name: "data", emptyDir: {}}]
				}
			}
		}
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
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: [
		"replicatemplates.rollout-operator.grafana.com",
		"zoneawarepoddisruptionbudgets.rollout-operator.grafana.com",
	]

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

_migrate: {
	topology: "deploy-loki"
	// The migrations clear what 0.3.2 ran as raw manifests, with no chart.
	from: major: 0
	if _migrate.fromEarlier if parameter.chartInstall if !parameter.migration.enabled {
		_refuse: "upgrading from loki 0.3.2, which ran Loki itself: the chart can't install over it. The logs 0.3.2 kept aren't carried over, and none are collected for the minute the chart's Loki takes to start. Set migration.enabled=true for the addon to delete 0.3.2's Loki and install the chart's, or disable 0.3.2 first and enable this version fresh": true & false
	}
	// 0.3.2's clusters placed its agents, and Loki ran on the hub; now they place Loki.
	if _migrate.fromEarlier if parameter.chartInstall if parameter.clusters != _|_ if !list.Contains(parameter.clusters, "local") {
		_refuse: "upgrading from loki 0.3.2: clusters now names where Loki runs, not where 0.3.2's agents ran, so \(strings.Join(parameter.clusters, ", ")) would move Loki off the hub. To keep Loki on the hub, add local or leave clusters out, and collect the other clusters' logs with the vector addon's agents": true & false
	}

	access: [
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["loki"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["services", "configmaps"], resourceNames: ["loki"], verbs: ["get", "delete"]},
		// The vector Configs check lists them in every namespace, so it can't name them.
		{apiGroups: ["vector.oam.dev"], resources: ["configs"], verbs: ["list"]},
	]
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
		components: [for c in _install.components {c}, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			// 0.3.2 applied these components: its namespace, which holds Loki, and the volume that held its logs. Orphan,
			// not strategy never: a strategy is fixed when a resource is dispatched, so only propagation is read at deletion.
			type: "garbage-collect"
			name: "loki-keep-0x"
			properties: rules: [{
				selector: componentNames: ["addon-loki-ns", "loki-storage"]
				propagation: "orphan"
			}]
		}, {
			type: "topology"
			name: "deploy-loki"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}]
	}
}
