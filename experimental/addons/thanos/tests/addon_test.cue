import "vela/test"

_repo: "https://thanos-community.github.io/helm-charts"

// The crate's install: an Application holding the v1alpha1 line's source, which Applications name as
// thanos/v1alpha1/endpoint.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-thanos"
	spec: components: [{
		properties: {
			objects: [{
				kind: "SourceDefinition"
				metadata: name: "thanos-v1alpha1-endpoint"
				spec: {crate: "thanos", apiVersion: "v1alpha1"}
			}] @exact()
		}
	}]
}]

_s3: {
	endpoint: "http://shared-s3.storage:8333"
	bucket:   "metrics"
	secretRef: name: "metrics-s3"
}

// The keys of the bucket Secret, into every Thanos container's env.
_s3Env: [
	{name: "AWS_ACCESS_KEY_ID", valueFrom: secretKeyRef: {name: "metrics-s3", key: "accessKey"}},
	{name: "AWS_SECRET_ACCESS_KEY", valueFrom: secretKeyRef: {name: "metrics-s3", key: "secretKey"}},
]

_hubSidecar: "dnssrv+_grpc._tcp.prometheus-thanos-discovery.monitoring.svc.cluster.local"

"installs Thanos Query alone on the hub, reading the hub's Prometheus sidecar": test.#AddonRender & {
	addon: ".."
	expect: {
		components: thanos: {
			type: "helmchart"
			properties: {
				chart: {source: "thanos", repoURL: _repo, version: "0.55.0"}
				release: {name: "thanos", namespace: "monitoring"}
				values: {
					fullnameOverride: "thanos"
					"kube-prometheus-stack": enabled: false
					rustfs: enabled:                  false
					bucket: enabled:                  false
					global: {
						objstore?: _|_
						extraEnv?: _|_
						thanosRules: enabled:    false
						serviceMonitor: enabled: false
						pdb: enabled:            false
						resources?:              _|_
						image?:                  _|_
						imagePullSecrets?:       _|_
					}
					query: {
						replicaCount: 1
						endpoints: static: [_hubSidecar] @exact()
					}
					receive: enabled:       false
					storegateway: enabled:  false
					compactor: enabled:     false
					queryFrontend: enabled: false
				}
			}
		}
		components: "crate-thanos": _crateDefs
		components: "thanos-grafana-datasource": {
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "v1"
				kind:       "ConfigMap"
				metadata: {
					name:      "thanos-grafana-datasource"
					namespace: "monitoring"
					labels: grafana_datasource: "1"
				}
				data: "thanos-datasource.yaml": "apiVersion: 1\ndatasources:\n  - name: Thanos\n    type: prometheus\n    uid: thanos\n    access: proxy\n    url: http://thanos-query.monitoring:9090\n    isDefault: false\n"
			}] @exact()
		}
		application: spec: policies: [
			{type: "topology", name: "deploy-thanos", properties: {clusters: ["local"]} @exact()},
		] @contains()
	}
}

"objectStorage.s3 adds the Store Gateway and the Compactor, the keys from the Secret into every pod's env and none in the config": test.#AddonRender & {
	addon: ".."
	parameter: objectStorage: s3: _s3
	expect: components: thanos: properties: values: {
		bucket: {enabled: true, bucketweb: enabled: false}
		global: {
			objstore: {
				createSecret: true
				secretName:   "thanos-objstore"
				secretKey:    "objstore.yml"
				config:       "type: S3\nconfig:\n  endpoint: shared-s3.storage:8333\n  region: us-east-1\n  bucket: metrics\n  insecure: true\n  bucket_lookup_type: path\n  http_config:\n    insecure_skip_verify: false\n"
			} @exact()
			extraEnv: _s3Env @exact()
		}
		storegateway: {enabled: true, replicaCount: 1, persistence: size: "10Gi"}
		compactor: {
			enabled:      true
			replicaCount: 1
			vpa: enabled: false
			persistence: size: "10Gi"
			retention: {resolutionRaw: "30d", resolution5m: "90d", resolution1h: "365d"} @exact()
		}
		receive: enabled: false
	}
}

"s3 without keys runs on the pods' own identity, and without an endpoint is AWS": test.#AddonRender & {
	addon: ".."
	parameter: objectStorage: s3: {bucket: "metrics", region: "eu-west-1"}
	expect: components: thanos: properties: values: global: {
		objstore: config: "type: S3\nconfig:\n  endpoint: s3.eu-west-1.amazonaws.com\n  region: eu-west-1\n  bucket: metrics\n  insecure: false\n  bucket_lookup_type: virtual-hosted\n  http_config:\n    insecure_skip_verify: false\n"
		extraEnv?: _|_
	}
}

"objectStorage.secret names a Secret holding the whole objstore config": test.#AddonRender & {
	addon: ".."
	parameter: objectStorage: secret: {name: "gcs-objstore", key: "config.yaml"}
	expect: components: thanos: properties: values: {
		bucket: enabled: true
		global: {
			objstore: {createSecret: false, secretName: "gcs-objstore", secretKey: "config.yaml"} @exact()
			extraEnv?: _|_
		}
		storegateway: enabled: true
		compactor: enabled:    true
	}
}

"refuses s3 and a Secret at once": test.#AddonRender & {
	addon: ".."
	parameter: objectStorage: {s3: _s3, secret: name: "gcs-objstore"}
	expect: error: =~"objectStorage"
}

"refuses a bucket name S3 can't hold": test.#AddonRender & {
	addon: ".."
	parameter: objectStorage: s3: bucket: "Metrics_2"
	expect: error: =~"Metrics_2"
}

"refuses two clusters on one bucket: two Compactors corrupt it": test.#AddonRender & {
	addon: ".."
	parameter: {clusters: ["local", "eu-west"], objectStorage: s3: _s3}
	expect: error: =~"one Compactor per bucket"
}

"Query alone may run on several clusters": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "eu-west"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-thanos", properties: clusters: ["local", "eu-west"]}] @contains()
}

"retention reaches the Compactor": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: s3: _s3, retention: {raw: "14d", fiveMinutes: "8w", oneHour: "0d"}}
	expect: components: thanos: properties: values: compactor: retention: {resolutionRaw: "14d", resolution5m: "8w", resolution1h: "0d"} @exact()
}

"refuses a retention without a unit": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: s3: _s3, retention: raw: "30"}
	expect: error: =~"\"30\""
}

"storage sizes and classes the Store Gateway's and the Compactor's volumes": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: s3: _s3, storage: {size: "50Gi", storageClassName: "fast"}}
	expect: components: thanos: properties: values: {
		storegateway: persistence: {size: "50Gi", storageClass: "fast"}
		compactor: persistence: {size: "50Gi", storageClass: "fast"}
	}
}

"replicas reach Query and the Store Gateway, never the Compactor": test.#AddonRender & {
	addon: ".."
	parameter: {objectStorage: s3: _s3, replicas: 2}
	expect: components: thanos: properties: values: {
		query: replicaCount:        2
		storegateway: replicaCount: 2
		compactor: replicaCount:    1
	}
}

"highAvailability adds a PodDisruptionBudget to every component": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: thanos: properties: values: global: pdb: {enabled: true, maxUnavailable: 1} @exact()
}

"refuses highAvailability over one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error: =~"highAvailability needs replicas of 2 or more"
}

"queryFrontend runs the frontend in front of Query": test.#AddonRender & {
	addon: ".."
	parameter: {queryFrontend: true, replicas: 2}
	expect: components: thanos: properties: values: queryFrontend: {enabled: true, replicaCount: 2}
}

"hubPrometheus false leaves the hub's sidecar out, and endpoints add Store APIs the hub can reach": test.#AddonRender & {
	addon: ".."
	parameter: {hubPrometheus: false, endpoints: ["10.0.4.12:10901", "dnssrv+_grpc._tcp.thanos-query.eu-west.example.com"]}
	expect: components: thanos: properties: values: query: endpoints: static: ["10.0.4.12:10901", "dnssrv+_grpc._tcp.thanos-query.eu-west.example.com"] @exact()
}

"the hub's sidecar comes first, then endpoints": test.#AddonRender & {
	addon: ".."
	parameter: endpoints: ["10.0.4.12:10901"]
	expect: components: thanos: properties: values: query: endpoints: static: [_hubSidecar, "10.0.4.12:10901"] @exact()
}

"monitoring adds ServiceMonitors and the chart's rules": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: thanos: properties: values: global: {
		thanosRules: enabled:    true
		serviceMonitor: enabled: true
	}
}

"grafanaDatasource false ships no data source": test.#AddonRender & {
	addon: ".."
	parameter: grafanaDatasource: false
	expect: components: "thanos-grafana-datasource"?: _|_
}

"the data source follows the namespace": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "observability"
	expect: components: {
		thanos: properties: values: query: endpoints: static: ["dnssrv+_grpc._tcp.prometheus-thanos-discovery.observability.svc.cluster.local"]
		"thanos-grafana-datasource": properties: objects: [{
			metadata: namespace: "observability"
			data: "thanos-datasource.yaml": =~"url: http://thanos-query.observability:9090"
		}]
	}
}

"resources reach every Thanos pod": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: {cpu: "100m", memory: "256Mi"}
	expect: components: thanos: properties: values: global: resources: {requests: {cpu: "100m", memory: "256Mi"}} @exact()
}

"pod settings reach every Thanos pod": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "observability"
		tolerations: [{key: "dedicated", operator: "Equal", value: "observability", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["observability"]}]}]
		priorityClassName: "observability"
	}
	expect: components: thanos: properties: values: global: {
		nodeSelector: pool: "observability"
		tolerations: [{key: "dedicated", value: "observability"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [_]
		priorityClassName: "observability"
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "x"}]
	expect: error: =~"topologyKey"
}

"imageRegistry and imagePullSecrets reach every image": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["pull"]}
	expect: components: thanos: properties: values: global: {
		image: registry: "registry.example.com"
		imagePullSecrets: [{name: "pull"}] @exact()
	}
}

"values win over a parameter's mapping, and reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: query: {replicaCount: 3, extraArgs: ["--query.timeout=5m"]}}
	expect: components: thanos: properties: values: query: {replicaCount: 3, extraArgs: ["--query.timeout=5m"]}
}

"version takes a range within one minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.55.0"
	expect: components: thanos: properties: chart: version: "~0.55.0"
}

"refuses a chart older than 0.55.0, whose selectors changed": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.54.0"
	expect: error:      =~"version 0\\.54\\.0 is older than 0\\.55\\.0"
}

"refuses a range spanning minors on 0.x": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.55.0 <0.57.0"
	expect: error:      =~"version"
}

"flux: a HelmRelease, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: thanos: {
			type: "k8s-objects"
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: _repo
			}, {
				kind: "HelmRelease"
				metadata: name: "thanos"
				spec: {
					targetNamespace: "monitoring"
					chart: spec: {chart: "thanos", version: "0.55.0"}
					values: fullnameOverride: "thanos"
				}
			}] @exact()
		}
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: thanos: properties: objects: [{
			kind: "Application"
			metadata: name: "thanos"
			spec: {
				source: {repoURL: _repo, chart: "thanos", targetRevision: "0.55.0", helm: values: =~"fullnameOverride: thanos"}
				destination: namespace: "monitoring"
			}
		}] @exact()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the source alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: components: {
		thanos?:                      _|_
		"thanos-grafana-datasource"?: _|_
		"crate-thanos":               _crateDefs
	}
}
