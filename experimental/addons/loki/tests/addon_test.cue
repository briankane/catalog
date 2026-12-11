import "vela/test"

"installs Loki 22.0.1 alone in o11y-system, answering on loki:3100 with one tenant": test.#AddonRender & {
	addon: ".."
	expect: {
		components: loki: {
			type: "helmchart"
			properties: {
				chart: {source: "loki", repoURL: "https://grafana-community.github.io/helm-charts", version: "22.0.1"}
				release: {name: "loki", namespace: "o11y-system"}
				values: {
					deploymentMode: "Monolithic"
					read: replicas:    0
					write: replicas:   0
					backend: replicas: 0
					loki: {
						auth_enabled: false
						image: pullPolicy: "IfNotPresent"
						commonConfig: replication_factor: 1
						storage: {type: "filesystem"} @exact()
						schemaConfig: configs: [{from: "2024-04-01", store: "tsdb", object_store: "filesystem", schema: "v13", index: {prefix: "index_", period: "24h"}}] @exact()
						compactor: {retention_enabled: true, delete_request_store: "filesystem"} @exact()
						limits_config: {retention_period: "744h"} @exact()
					}
					singleBinary: {
						replicas: 1
						persistence: {enabled: true, size: "10Gi"} @exact()
						service: type: "ClusterIP"
						extraEnv?:     _|_
						resources?:    _|_
					}
					gateway: enabled:      false
					chunksCache: enabled:  false
					resultsCache: enabled: false
					lokiCanary: enabled:   false
					test: enabled:         false
					monitoring: {serviceMonitor: enabled: false, rules: enabled: false, alerts: enabled: false, dashboards: enabled: false}
					global?:           _|_
					imagePullSecrets?: _|_
				}
			}
		}
		application: spec: policies: [{type: "topology", name: "deploy-loki", properties: clusters: ["local"]}] @contains()
	}
}

"alert rules load from ConfigMaps in every namespace, with a ClusterRole that reads ConfigMaps and nothing else": test.#AddonRender & {
	addon: ".."
	expect: components: loki: properties: values: {
		sidecar: rules: {enabled: true, searchNamespace: "ALL", resource: "configmap", folder: "/rules/fake"}
		rbac: {useExistingRole: "o11y-system-loki-rules"} @exact()
		loki: rulerConfig: {storage: {type: "local", local: directory: "/rules"}, alertmanager_url: "http://prometheus-alertmanager.monitoring:9093"}
		extraObjects: [{
			kind: "ClusterRole"
			metadata: name: "o11y-system-loki-rules"
			rules: [{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "watch", "list"]}] @exact()
		}] @contains()
	}
}

"alertmanagerURL names another Alertmanager": test.#AddonRender & {
	addon: ".."
	parameter: alertmanagerURL: "http://alertmanager.ops:9093"
	expect: components: loki: properties: values: loki: rulerConfig: alertmanager_url: "http://alertmanager.ops:9093"
}

"rules false turns the sidecar and its ClusterRole off": test.#AddonRender & {
	addon: ".."
	parameter: rules: false
	expect: components: loki: properties: values: {
		sidecar: rules: {enabled: false} @exact()
		rbac?: _|_
		loki: rulerConfig?: _|_
		extraObjects: [{kind: "ClusterRole", metadata: name: "o11y-system-loki-rules"}] @contains() @not()
	}
}

"a Loki data source for the grafana addon's sidecar": test.#AddonRender & {
	addon: ".."
	expect: components: loki: properties: values: extraObjects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: "loki-grafana-datasource", labels: grafana_datasource: "1"}
		data: "loki.yaml": "apiVersion: 1\ndatasources:\n  - name: Loki\n    uid: loki\n    type: loki\n    access: proxy\n    url: http://loki.o11y-system:3100"
	}] @contains()
}

"grafanaDatasource false leaves it out": test.#AddonRender & {
	addon: ".."
	parameter: grafanaDatasource: false
	expect: components: loki: properties: values: extraObjects: [{kind: "ConfigMap", metadata: name: "loki-grafana-datasource"}] @contains() @not()
}

"namespace moves Loki and the address the data source names": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "logging"
	expect: components: loki: properties: {
		release: namespace: "logging"
		values: extraObjects: [{kind: "ConfigMap", data: "loki.yaml": =~"url: http://loki.logging:3100"}] @contains()
	}
}

"storage and storageClassName size Loki's volume": test.#AddonRender & {
	addon: ".."
	parameter: {storage: "50Gi", storageClassName: "fast"}
	expect: components: loki: properties: values: singleBinary: persistence: {enabled: true, size: "50Gi", storageClass: "fast"}
}

"objectStorage on the seaweedfs addon: path style, the access key from its Secret, never in the values": test.#AddonRender & {
	addon: ".."
	parameter: objectStorage: {endpoint: "http://shared-s3.storage:8333", bucket: "logs", secretRef: name: "logs-s3"}
	expect: components: loki: properties: values: {
		loki: {
			storage: {
				type: "s3"
				bucketNames: {chunks: "logs", ruler: "logs"}
				s3: {endpoint: "http://shared-s3.storage:8333", region: "us-east-1", s3ForcePathStyle: true, insecure: false} @exact()
			}
			schemaConfig: configs: [{object_store: "s3"}]
			compactor: delete_request_store: "s3"
		}
		singleBinary: extraEnv: [
			{name: "AWS_ACCESS_KEY_ID", valueFrom: secretKeyRef: {name: "logs-s3", key: "accessKey"}},
			{name: "AWS_SECRET_ACCESS_KEY", valueFrom: secretKeyRef: {name: "logs-s3", key: "secretKey"}},
		] @exact()
	}
}

"objectStorage on AWS: no endpoint, virtual-host style, the pod's own identity": test.#AddonRender & {
	addon: ".."
	parameter: objectStorage: {bucket: "acme-logs", region: "eu-west-1"}
	expect: components: loki: properties: values: {
		loki: storage: s3: {region: "eu-west-1", s3ForcePathStyle: false, insecure: false} @exact()
		singleBinary: extraEnv?: _|_
	}
}

"objectStorage takes other key names and an explicit path style": test.#AddonRender & {
	addon: ".."
	parameter: objectStorage: {endpoint: "https://minio.example.com", bucket: "logs", pathStyle: false, insecure: true, secretRef: {name: "minio", accessKeyIdKey: "user", secretAccessKeyKey: "pass"}}
	expect: components: loki: properties: values: {
		loki: storage: s3: {s3ForcePathStyle: false, insecure: true}
		singleBinary: extraEnv: [{valueFrom: secretKeyRef: key: "user"}, {valueFrom: secretKeyRef: key: "pass"}]
	}
}

"replicas 3 on object storage write each line to three": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 3, objectStorage: bucket: "logs"}
	expect: components: loki: properties: values: {
		singleBinary: replicas: 3
		loki: commonConfig: replication_factor: 3
	}
}

"replicas 2 keep one copy of each line": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, objectStorage: bucket: "logs"}
	expect: components: loki: properties: values: loki: commonConfig: replication_factor: 1
}

"refuses more than one replica on the filesystem": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: error: =~"replicas above 1 need objectStorage"
}

"retention per namespace and per stream, by the vector addon's label": test.#AddonRender & {
	addon: ".."
	parameter: retention: {
		period: "30d"
		namespaces: [{namespace: "dev", period: "24h"}]
		streams: [{selector: "{app=\"audit\"}", period: "1y"}]
	}
	expect: components: loki: properties: values: loki: limits_config: {
		retention_period: "30d"
		retention_stream: [
			{selector: "{vector_namespace=\"dev\"}", priority: 1, period: "24h"},
			{selector: "{app=\"audit\"}", priority: 2, period: "1y"},
		] @exact()
	}
}

"retention.namespaceLabel names another agent's label": test.#AddonRender & {
	addon: ".."
	parameter: retention: {namespaces: [{namespace: "dev", period: "7d"}], namespaceLabel: "namespace"}
	expect: components: loki: properties: values: loki: limits_config: retention_stream: [{selector: "{namespace=\"dev\"}"}]
}

"refuses a retention period Loki can't read": test.#AddonRender & {
	addon: ".."
	parameter: retention: period: "a month"
	expect: error: =~"a month"
}

"serviceType exposes Loki's own Service": test.#AddonRender & {
	addon: ".."
	parameter: serviceType: "LoadBalancer"
	expect: components: loki: properties: values: singleBinary: service: type: "LoadBalancer"
}

"caches turns both memcached caches on": test.#AddonRender & {
	addon: ".."
	parameter: caches: true
	expect: components: loki: properties: values: {chunksCache: enabled: true, resultsCache: enabled: true}
}

"monitoring: ServiceMonitor, rules, alerts and dashboards": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: loki: properties: values: monitoring: {serviceMonitor: enabled: true, rules: enabled: true, alerts: enabled: true, dashboards: enabled: true}
}

"pods: resources, placement, priority, registry and pull secrets": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "500m", memory: "1Gi"}
		nodeSelector: role: "logs"
		tolerations: [{key: "logs", operator: "Exists", effect: "NoSchedule"}]
		priorityClassName: "high"
		imageRegistry:     "registry.example.com/"
		imagePullSecrets: ["pull"]
		imagePullPolicy: "Always"
	}
	expect: components: loki: properties: values: {
		singleBinary: {
			resources: requests: {cpu: "500m", memory: "1Gi"}
			nodeSelector: role: "logs"
			tolerations: [{key: "logs", operator: "Exists", effect: "NoSchedule"}]
		}
		global: {imageRegistry: "registry.example.com", priorityClassName: "high"} @exact()
		imagePullSecrets: [{name: "pull"}] @exact()
		loki: image: pullPolicy:    "Always"
		sidecar: image: pullPolicy: "Always"
	}
}

"values win over a parameter": test.#AddonRender & {
	addon: ".."
	parameter: values: {loki: limits_config: retention_period: "90d", singleBinary: persistence: size: "1Ti"}
	expect: components: loki: properties: values: {
		loki: limits_config: retention_period: "90d"
		singleBinary: persistence: {size: "1Ti", enabled: true}
	}
}

"clusters places Loki": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["spoke"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-loki", properties: clusters: ["spoke"]}] @contains()
}

"chartInstall false installs no Loki": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: components: "loki"?: _|_
}

"installWith flux: a HelmRelease": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: loki: type: "k8s-objects"
}

"installWith argo: an Argo CD Application": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: loki: type: "k8s-objects"
}

"version takes a range in one major": test.#AddonRender & {
	addon: ".."
	parameter: version: "^22.0.0"
	expect: components: loki: properties: chart: version: "^22.0.0"
}

"refuses a chart before 22.0.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "21.6.7"
	expect: error: =~"22.0.0"
}

// loki 0.3's parameters, as a stored install still carries them.

"0.3's agentOnly installs no Loki": test.#AddonRender & {
	addon: ".."
	parameter: agentOnly: true
	expect: components: "loki"?: _|_
}

"0.3's agentOnly false installs Loki": test.#AddonRender & {
	addon: ".."
	parameter: agentOnly: false
	expect: components: loki: type: "helmchart"
}

"0.3's empty serviceType is ClusterIP": test.#AddonRender & {
	addon: ".."
	parameter: serviceType: ""
	expect: components: loki: properties: values: singleBinary: service: type: "ClusterIP"
}

"0.3's agent and image settings are accepted and change nothing": test.#AddonRender & {
	addon: ".."
	parameter: {
		agent:                 "vector"
		image:                 "grafana/loki:2.6.1"
		promtailImage:         "grafana/promtail"
		vectorImage:           "timberio/vector:0.25.2-distroless-libc"
		vectorControllerImage: "oamdev/vector-controller:0.2.2"
		stdout:                "all"
		lokiURL:               "http://loki:3100/"
	}
	expect: components: loki: properties: values: {
		loki: image: {pullPolicy: "IfNotPresent"} @exact()
		singleBinary: extraEnv?: _|_
	}
}

// Kubernetes events, carried forward from 0.3.2's event logger.

"events: an Alloy beside Loki pushes the cluster's Kubernetes events to it, with no agent": test.#AddonRender & {
	addon: ".."
	expect: components: loki: properties: values: extraObjects: [{
		apiVersion: "v1"
		kind:       "ServiceAccount"
		metadata: name: "loki-events"
	}, {
		kind: "ClusterRole"
		metadata: name: "o11y-system-loki-events"
		rules: [{apiGroups: [""], resources: ["events"], verbs: ["get", "list", "watch"]}] @exact()
	}, {
		kind: "ClusterRoleBinding"
		metadata: name: "o11y-system-loki-events"
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "o11y-system-loki-events"}
		subjects: [{kind: "ServiceAccount", name: "loki-events", namespace: "o11y-system"}]
	}, {
		kind: "ConfigMap"
		metadata: name: "loki-events"
		data: "config.alloy": =~#"(?s)loki\.source\.kubernetes_events "events" \{\n  job_name   = "kubernetes-events"\n  log_format = "json".*url = "http://loki\.o11y-system:3100/loki/api/v1/push""#
	}, {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "loki-events"
		spec: {
			replicas: 1
			strategy: type: "Recreate"
			template: spec: {
				serviceAccountName: "loki-events"
				securityContext: {runAsNonRoot: true, runAsUser: 473, runAsGroup: 473, fsGroup: 473, seccompProfile: type: "RuntimeDefault"}
				containers: [{
					name:  "alloy"
					image: "grafana/alloy:v1.22.1@sha256:74a1164f67d9ca7aa08e2d83cbe757bfcc1347376f89b90ac41ab1b668881ee9"
					args: ["run", "/etc/alloy/config.alloy", "--storage.path=/var/lib/alloy/data", "--server.http.listen-addr=0.0.0.0:12345"]
					imagePullPolicy: "IfNotPresent"
					securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
				}]
			}
		}
	}] @contains()
}

"events copy each event's namespace into the label per-namespace retention reads": test.#AddonRender & {
	addon: ".."
	expect: components: loki: properties: values: extraObjects: [{
		kind: "ConfigMap"
		metadata: name: "loki-events"
		data: "config.alloy": =~#"source_labels = \["namespace"\]\n    target_label  = "vector_namespace""#
	}] @contains()
}

"events follow namespaceLabel, and copy nothing when it is namespace itself": test.#AddonRender & {
	addon: ".."
	parameter: retention: namespaceLabel: "namespace"
	expect: components: loki: properties: values: extraObjects: [{
		kind: "ConfigMap"
		metadata: name: "loki-events"
		data: "config.alloy": !~"loki.relabel"
	}] @contains()
}

"events false leaves the collector out": test.#AddonRender & {
	addon: ".."
	parameter: events: false
	expect: components: loki: properties: values: extraObjects: [{metadata: name: =~"^loki-events$|-loki-events$"}] @contains() @not()
}

"events pull from imageRegistry, with Loki's pull secrets and priority": test.#AddonRender & {
	addon: ".."
	parameter: {
		imageRegistry: "registry.example.com/"
		imagePullSecrets: ["pull"]
		priorityClassName: "high"
		imagePullPolicy:   "Always"
	}
	expect: components: loki: properties: values: extraObjects: [{
		kind: "Deployment"
		spec: template: spec: {
			imagePullSecrets: [{name: "pull"}]
			priorityClassName: "high"
			containers: [{image: =~"^registry.example.com/grafana/alloy:v1.22.1@", imagePullPolicy: "Always"}]
		}
	}] @contains()
}

"events follow namespace and the release": test.#AddonRender & {
	addon: ".."
	parameter: {namespace: "logging", releaseName: "logs"}
	expect: components: loki: properties: values: extraObjects: [{
		kind: "ClusterRoleBinding"
		metadata: name: "logging-logs-loki-events"
		subjects: [{name: "logs-loki-events", namespace: "logging"}]
	}, {
		kind: "ConfigMap"
		data: "config.alloy": =~"http://logs-loki.logging:3100/loki/api/v1/push"
	}] @contains()
}
