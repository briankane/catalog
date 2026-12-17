import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's traits, which Applications name as
// alloy/v1alpha1/<name>, each installed with the pipeline that reads it.
_crate: {
	_names: [...string]
	out: properties: objects: [{
		kind: "Application"
		metadata: name: "crate-alloy"
		spec: components: [if len(_names) > 0 {
			properties: objects: [for n in _names {
				kind: "TraitDefinition"
				metadata: name: "alloy-v1alpha1-\(n)"
				spec: {crate: "alloy", apiVersion: "v1alpha1"}
			}] @contains()
		}]
	}]
}

_url: "https://raw.githubusercontent.com/grafana/alloy/helm-chart/1.16.1/operations/helm/charts/alloy/charts/crds/crds/monitoring.grafana.com_podlogs.yaml"

// The Job applying the PodLogs CRD, before the charts, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^alloy-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["alloy-crds-access"]
	properties: env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "alloy-addon"}] @exact()
}

_verbs: ["get", "list", "watch"]
_clusterName: {name: "CLUSTER_NAME", valueFrom: configMapKeyRef: {name: "alloy-cluster", key: "name", optional: true}}

// The agent's config with every parameter at its default: each pod's files on this node to the loki addon.
_defaultConfig: """
	logging {
		level  = "info"
		format = "logfmt"
	}

	discovery.kubernetes "pods" {
		role = "pod"
		selectors {
			role  = "pod"
			field = "spec.nodeName=" + sys.env("HOSTNAME")
		}
	}

	discovery.relabel "pod_logs" {
		targets = discovery.kubernetes.pods.targets
		rule {
			source_labels = ["__meta_kubernetes_namespace"]
			target_label  = "namespace"
		}
		rule {
			source_labels = ["__meta_kubernetes_pod_name"]
			target_label  = "pod"
		}
		rule {
			source_labels = ["__meta_kubernetes_pod_container_name"]
			target_label  = "container"
		}
		rule {
			source_labels = ["__meta_kubernetes_pod_label_app_oam_dev_name"]
			target_label  = "app"
		}
		rule {
			source_labels = ["__meta_kubernetes_namespace", "__meta_kubernetes_pod_container_name"]
			separator     = "/"
			target_label  = "job"
		}
		rule {
			source_labels = ["__meta_kubernetes_namespace", "__meta_kubernetes_pod_label_app_oam_dev_component"]
			separator     = "/"
			regex         = "(.+/.+)"
			target_label  = "job"
		}
		rule {
			source_labels = ["__meta_kubernetes_pod_uid", "__meta_kubernetes_pod_container_name"]
			separator     = "/"
			target_label  = "__path__"
			replacement   = "/var/log/pods/*$1/*.log"
		}
	}

	local.file_match "pod_logs" {
		path_targets = discovery.relabel.pod_logs.output
	}

	loki.source.file "pod_logs" {
		targets    = local.file_match.pod_logs.targets
		forward_to = [loki.process.pod_logs.receiver]
	}

	loki.process "pod_logs" {
		stage.cri { }
		// One stream per container, not per log file.
		stage.label_drop {
			values = ["filename"]
		}
		forward_to = [loki.relabel.cluster.receiver]
	}

	loki.relabel "cluster" {
		forward_to = [loki.write.loki.receiver]
		rule {
			target_label  = "cluster"
			replacement   = sys.env("CLUSTER_NAME")
		}
	}

	loki.write "loki" {
		endpoint {
			url = "http://loki.o11y-system:3100/loki/api/v1/push"
		}
	}
	
	"""

"installs Alloy 1.16.1 into alloy as a DaemonSet tailing every pod's files to the loki addon, after the CRDs Job": test.#AddonRender & {
	addon: ".."
	expect: {
		components: alloy: {
			type: "helmchart"
			dependsOn: [=~"^alloy-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "alloy", repoURL: "https://grafana.github.io/helm-charts", version: "1.16.1"}
				release: {name: "alloy", namespace: "alloy"}
				options: includeCRDs: false
				values: {
					crds: create: false
					global: image: {registry?: _|_, pullSecrets?: _|_}
					alloy: {
						configMap: content: _defaultConfig
						clustering: enabled: true
						enableReporting: false
						storagePath:     "/var/lib/alloy"
						mounts: {varlog: true, extra: [{name: "alloy-state", mountPath: "/var/lib/alloy"}] @exact()}
						securityContext: {
							runAsUser:                0
							allowPrivilegeEscalation: false
							capabilities: drop: ["ALL"]
							seccompProfile: type: "RuntimeDefault"
						}
						extraEnv: [_clusterName] @exact()
						extraPorts?: _|_
						resources?:  _|_
					}
					controller: {
						type: "daemonset"
						volumes: extra: [{name: "alloy-state", hostPath: {path: "/var/lib/alloy-alloy", type: "DirectoryOrCreate"}}] @exact()
						nodeSelector?: _|_
						tolerations?:  _|_
					}
					rbac: {
						rules: [{apiGroups: [""], resources: ["pods", "namespaces"], verbs: _verbs}] @exact()
						clusterRules: [{apiGroups: [""], resources: ["nodes"], verbs: _verbs}] @exact()
					}
					service: internalTrafficPolicy: "Cluster"
					serviceMonitor: enabled: false
				}
			}
		}
		components: "alloy-events"?: _|_
		components: "crate-alloy": (_crate & {_names: []}).out
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: _url}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-alloy", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "alloy-crds-clean-up", type: "garbage-collect"},
				{name: "alloy-components", type: "override"},
			] @contains()
			workflow: steps: [
				{name: "install-owners", type: "alloy-install-check"},
				{name: "vector-check", type: "alloy-vector-check", properties: {collect: "all"} @exact()},
				{name: "deploy", type: "deploy", properties: policies: ["alloy-components", "deploy-alloy"]},
				{name: "crate-alloy", type: "apply-component"},
			] @exact()
		}
		plan: definitions: {
			"alloy/v1alpha1/pod-logs": false
			"alloy/v1alpha1/otlp":     false
			"alloy/v1alpha1/profiles": false
		}
	}
}

"the RBAC never reaches Secrets or ConfigMaps, whatever is on": test.#AddonRender & {
	addon: ".."
	parameter: {
		logs: collect: "selected"
		events: true
		traces: url: "tempo.tempo:4317"
		profiles: {}
		metrics: url: "http://prometheus.example.com/api/v1/write"
	}
	expect: components: alloy: properties: values: rbac: rules: [...{resources: [...!="secrets" & !="configmaps"]}]
	expect: components: "alloy-events": properties: values: rbac: rules: [...{resources: [...!="secrets" & !="configmaps"]}]
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "alloy-crds-access": properties: objects: [{kind: "ServiceAccount"}, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
	}, {kind: "ClusterRoleBinding"}] @exact()
}

"crdsURL points the Job at a mirror": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/alloy/"
	expect: application: spec: components: [_crdsJob & {properties: env: [_, {value: "https://mirror.example.com/alloy/helm-chart/1.16.1/operations/helm/charts/alloy/charts/crds/crds/monitoring.grafana.com_podlogs.yaml"}, _]}] @contains()
}

"version names the chart and the CRD's release": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.15.0"
	expect: {
		components: alloy: properties: chart: version: "1.15.0"
		application: spec: components: [_crdsJob & {properties: env: [_, {value: =~"/helm-chart/1\\.15\\.0/"}, _]}] @contains()
	}
}

"refuses a range, since the Job applies one release's CRD": test.#AddonRender & {
	addon: ".."
	parameter: version: "^1.16.0"
	expect: error: =~"version \\^1\\.16\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses a chart older than 1.5.0, whose Alloy lacks what the configs use": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.4.0"
	expect: error: =~"version 1\\.4\\.0 is older than 1\\.5\\.0"
}

"namespace moves the release, and the state directory with it": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "telemetry"
	expect: components: alloy: properties: {
		release: namespace: "telemetry"
		values: controller: volumes: extra: [{hostPath: path: "/var/lib/alloy-telemetry"}]
	}
}

"logs.collect=selected reads PodLogs through the API, with no host logs mounted, and installs pod-logs": test.#AddonRender & {
	addon: ".."
	parameter: logs: collect: "selected"
	expect: {
		components: alloy: properties: values: {
			alloy: {
				mounts: varlog: false
				configMap: content: =~"loki.source.podlogs \"pod_logs\"" & !~"loki.source.file"
			}
			rbac: rules: [
				{apiGroups: [""], resources: ["pods", "namespaces"], verbs: _verbs},
				{apiGroups: [""], resources: ["pods/log"], verbs: _verbs},
				{apiGroups: ["monitoring.grafana.com"], resources: ["podlogs"], verbs: _verbs},
			] @exact()
		}
		components: "crate-alloy": (_crate & {_names: ["pod-logs"]}).out
		plan: definitions: "alloy/v1alpha1/pod-logs": true
	}
}

"logs.collect=selected keeps each PodLogs to its own namespace's pods, and sets where a line came from itself": test.#AddonRender & {
	addon: ".."
	parameter: logs: collect: "selected"
	expect: components: alloy: properties: values: alloy: configMap: content: =~"""
		loki.relabel "pod_logs" {
			forward_to = \\[loki.relabel.cluster.receiver\\]
			rule {
				source_labels = \\["__meta_kubernetes_namespace"\\]
				target_label  = "__meta_kubernetes_podlogs_namespace"
				action        = "keepequal"
			}
			rule {
				source_labels = \\["__meta_kubernetes_namespace"\\]
				target_label  = "namespace"
			}
		"""
}

"logs.collect=off tails nothing and sends nothing to Loki, and needs no vector check": test.#AddonRender & {
	addon: ".."
	parameter: {logs: collect: "off", traces: url: "tempo.tempo:4317"}
	expect: {
		components: alloy: properties: values: alloy: {
			mounts: varlog: false
			configMap: content: !~"loki\\."
		}
		application: spec: workflow: steps: [{type: "alloy-vector-check"}] @contains() @not()
	}
}

"logs.loki takes a tenant, and basic auth from the credentials Secret": test.#AddonRender & {
	addon: ".."
	parameter: logs: loki: {url: "https://logs.example.com/loki/api/v1/push", tenantID: "platform", auth: "basic"}
	expect: components: alloy: properties: values: alloy: {
		configMap: content: =~"""
			loki.write "loki" {
				endpoint {
					url = "https://logs.example.com/loki/api/v1/push"
					tenant_id = "platform"
					basic_auth {
						username = sys.env\\("LOKI_USERNAME"\\)
						password = sys.env\\("LOKI_PASSWORD"\\)
					}
				}
			}
			"""
		extraEnv: [_clusterName, {
			name: "LOKI_USERNAME"
			valueFrom: secretKeyRef: {name: "alloy-sink-credentials", key: "loki-username", optional: true}
		}, {
			name: "LOKI_PASSWORD"
			valueFrom: secretKeyRef: {name: "alloy-sink-credentials", key: "loki-password", optional: true}
		}] @exact()
	}
}

"logs.loki bearer auth reads loki-token, from a Secret credentialsSecret names": test.#AddonRender & {
	addon: ".."
	parameter: {logs: loki: auth: "bearer", credentialsSecret: "platform-sinks"}
	expect: components: alloy: properties: values: alloy: {
		configMap: content: =~"\t\tbearer_token = sys.env\\(\"LOKI_TOKEN\"\\)"
		extraEnv: [_clusterName, {name: "LOKI_TOKEN", valueFrom: secretKeyRef: {name: "platform-sinks", key: "loki-token", optional: true}}] @exact()
	}
}

"logs.namespaceLabel names the label each line's namespace goes in": test.#AddonRender & {
	addon: ".."
	parameter: logs: namespaceLabel: "vector_namespace"
	expect: components: alloy: properties: values: alloy: configMap: content: =~"""
		\\trule {
		\\t\\tsource_labels = \\["__meta_kubernetes_namespace"\\]
		\\t\\ttarget_label  = "vector_namespace"
		\\t}
		"""
}

"events adds alloy-events, one replica watching every event, with its own small RBAC": test.#AddonRender & {
	addon: ".."
	parameter: events: true
	expect: {
		components: "alloy-events": {
			type: "helmchart"
			dependsOn: [=~"^alloy-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "alloy", version: "1.16.1"}
				release: {name: "alloy-events", namespace: "alloy"}
				values: {
					crds: create: false
					alloy: {
						configMap: content: =~"loki.source.kubernetes_events \"events\"" & !~"loki.source.file"
						clustering: enabled: false
						enableReporting: false
						mounts: varlog: false
						securityContext: {runAsNonRoot: true, runAsUser: 473, allowPrivilegeEscalation: false, capabilities: drop: ["ALL"]}
						extraEnv: [_clusterName] @exact()
					}
					controller: {type: "deployment", replicas: 1, updateStrategy: type: "Recreate"}
					rbac: {
						rules: [{apiGroups: [""], resources: ["events"], verbs: _verbs}] @exact()
						clusterRules: [{apiGroups: [""], resources: ["nodes"], verbs: _verbs}] @exact()
					}
				}
			}
		}
		plan: scenarios: events: true
	}
}

"events go to Loki even with logs.collect=off": test.#AddonRender & {
	addon: ".."
	parameter: {events: true, logs: {collect: "off", loki: auth: "bearer"}}
	expect: components: "alloy-events": properties: values: alloy: {
		configMap: content: =~"bearer_token = sys.env\\(\"LOKI_TOKEN\"\\)"
		extraEnv: [_clusterName, {name: "LOKI_TOKEN"}] @exact()
	}
}

"traces open OTLP on 4317 and 4318, served by the Alloy on the caller's own node, and install otlp": test.#AddonRender & {
	addon: ".."
	parameter: traces: {url: "tempo.tempo:4317", insecure: true}
	expect: {
		components: alloy: properties: values: {
			alloy: {
				extraPorts: [
					{name: "otlp-grpc", port: 4317, targetPort: 4317, protocol: "TCP"},
					{name: "otlp-http", port: 4318, targetPort: 4318, protocol: "TCP"},
				] @exact()
				configMap: content: =~"""
					otelcol.exporter.otlp "traces" {
						client {
							endpoint = "tempo.tempo:4317"
							tls {
								insecure = true
							}
						}
					}
					"""
			}
			service: internalTrafficPolicy: "Local"
			rbac: rules: [{apiGroups: ["apps"], resources: ["replicasets"], verbs: _verbs}] @contains()
		}
		components: "crate-alloy": (_crate & {_names: ["otlp"]}).out
		plan: definitions: "alloy/v1alpha1/otlp": true
	}
}

"traces over HTTP use the otlphttp exporter, signing in with basic auth": test.#AddonRender & {
	addon: ".."
	parameter: traces: {url: "https://otlp.example.com", protocol: "http", auth: "basic"}
	expect: components: alloy: properties: values: alloy: {
		configMap: content: =~"otelcol.auth.basic \"traces\"" & =~"otelcol.exporter.otlphttp \"traces\" \\{\n\tclient \\{\n\t\tendpoint = \"https://otlp.example.com\"\n\t\tauth     = otelcol.auth.basic.traces.handler"
		extraEnv: [_clusterName, {name: "TRACES_USERNAME"}, {name: "TRACES_PASSWORD"}] @exact()
	}
}

"profiles pull pprof from the annotated pods on each node, to Pyroscope, and install profiles": test.#AddonRender & {
	addon: ".."
	parameter: {logs: collect: "off", profiles: tenantID: "shop"}
	expect: {
		components: alloy: properties: values: alloy: configMap: content: =~"discovery.kubernetes \"pods\"" & =~"pyroscope.scrape \"cpu\"" & =~"pyroscope.scrape \"fgprof\"" & =~"""
			pyroscope.write "pyroscope" {
				endpoint {
					url = "http://pyroscope.pyroscope:4040"
					headers = {"X-Scope-OrgID" = "shop"}
				}
			}
			"""
		components: "crate-alloy": (_crate & {_names: ["profiles"]}).out
		plan: definitions: "alloy/v1alpha1/profiles": true
	}
}

"metrics scrape every ServiceMonitor and PodMonitor, clustered, and remote-write them": test.#AddonRender & {
	addon: ".."
	parameter: metrics: {url: "https://metrics.example.com/api/v1/write", auth: "bearer"}
	expect: components: alloy: properties: values: {
		alloy: {
			configMap: content: =~"prometheus.operator.servicemonitors \"monitors\"" & =~"prometheus.operator.podmonitors \"monitors\"" & =~"url = \"https://metrics.example.com/api/v1/write\"\n\t\tbearer_token = sys.env\\(\"METRICS_TOKEN\"\\)"
			extraEnv: [_clusterName, {name: "METRICS_TOKEN"}] @exact()
		}
		rbac: rules: [
			{apiGroups: ["", "discovery.k8s.io"], resources: ["endpoints", "endpointslices", "services"], verbs: _verbs},
			{apiGroups: ["monitoring.coreos.com"], resources: ["servicemonitors", "podmonitors"], verbs: _verbs},
		] @contains()
	}
}

"named clusters each get the alloy-cluster ConfigMap their signals are labelled from, before the charts": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "eu-1"]
	expect: {
		components: alloy: properties: values: controller: podAnnotations: "alloy.addons.oam.dev/clusters": "local,eu-1"
		components: "alloy-cluster-eu-1": {
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "v1"
				kind:       "Namespace"
				metadata: name: "alloy"
			}, {
				apiVersion: "v1"
				kind:       "ConfigMap"
				metadata: {name: "alloy-cluster", namespace: "alloy"}
				data: name: "eu-1"
			}] @exact()
		}
		application: spec: {
			policies: [
				{type: "topology", name: "deploy-alloy", properties: clusters: ["local", "eu-1"]},
				{type: "topology", name: "alloy-cluster-eu-1", properties: clusters: ["eu-1"]},
				{type: "override", name: "alloy-cluster-eu-1-only", properties: selector: ["alloy-cluster-eu-1"]},
				{type: "override", name: "alloy-components", properties: selector: ["alloy", ...!~"^alloy-cluster-"]},
				{type: "take-over", properties: rules: [{selector: resourceTypes: ["Namespace"]}]},
				{type: "shared-resource", properties: rules: [{selector: resourceTypes: ["Namespace"]}]},
				{type: "garbage-collect", properties: rules: [{selector: resourceTypes: ["Namespace"], strategy: "never"}]},
			] @contains()
			workflow: steps: [
				{name: "install-owners"},
				{name: "vector-check"},
				{name: "cluster-name-local", type: "deploy", properties: policies: ["alloy-cluster-local-only", "alloy-cluster-local"]},
				{name: "cluster-name-eu-1", type: "deploy", properties: policies: ["alloy-cluster-eu-1-only", "alloy-cluster-eu-1"]},
				{name: "deploy", type: "deploy", properties: policies: ["alloy-components", "deploy-alloy"]},
				{name: "crate-alloy"},
			] @exact()
		}
	}
}

"monitoring adds a ServiceMonitor to each release": test.#AddonRender & {
	addon: ".."
	parameter: {monitoring: true, events: true}
	expect: {
		components: alloy: properties: values: serviceMonitor: enabled: true
		components: "alloy-events": properties: values: serviceMonitor: enabled: true
	}
}

"the pod settings reach both releases": test.#AddonRender & {
	addon: ".."
	parameter: {
		events: true
		resources: requests: {cpu: "100m", memory: "128Mi"}
		nodeSelector: pool: "general"
		tolerations: [{operator: "Exists"}]
		priorityClassName: "system-node-critical"
		imageRegistry:     "registry.example.com"
		imagePullSecrets: ["pull"]
	}
	expect: {
		components: alloy: properties: values: {
			global: image: {registry: "registry.example.com", pullSecrets: [{name: "pull"}]}
			alloy: resources: requests: {cpu: "100m", memory: "128Mi"}
			controller: {nodeSelector: pool: "general", tolerations: [{operator: "Exists"}], priorityClassName: "system-node-critical"}
		}
		components: "alloy-events": properties: values: {
			global: image: registry: "registry.example.com"
			alloy: resources: requests: {cpu: "10m", memory: "64Mi"}
			controller: {nodeSelector: pool: "general", priorityClassName: "system-node-critical"}
		}
	}
}

"values override any chart setting, keyed by release": test.#AddonRender & {
	addon: ".."
	parameter: values: alloy: alloy: configMap: content: "logging {\n}\n"
	expect: components: alloy: properties: values: alloy: {configMap: content: "logging {\n}\n", clustering: enabled: true}
}

"flux: HelmReleases that skip the CRD, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", events: true}
	expect: {
		components: alloy: {
			type: "k8s-objects"
			dependsOn: [=~"^alloy-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://grafana.github.io/helm-charts"
			}, {
				kind: "HelmRelease"
				metadata: name: "alloy"
				spec: {
					targetNamespace: "alloy"
					chart: spec: {chart: "alloy", version: "1.16.1"}
					install: crds: "Skip"
					values: alloy: clustering: enabled: true
				}
			}] @exact()
		}
		// The events release is a component of its own, from the same repository, waiting for nothing but the Job.
		components: "alloy-events": {
			type: "k8s-objects"
			dependsOn: [=~"^alloy-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRelease"
				metadata: name: "alloy-events"
				spec: {releaseName: "alloy-events", chart: spec: {chart: "alloy", sourceRef: name: "alloy"}}
			}] @exact()
		}
		application: spec: workflow: steps: [{name: "install-owners"}, {name: "vector-check"}, {name: "deploy"}, {name: "install-ready", properties: policies: ["deploy-alloy"]}, {name: "crate-alloy"}] @exact()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: Argo CD Applications that skip the CRD, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: alloy: properties: objects: [{
			kind: "Application"
			metadata: name: "alloy"
			spec: {
				source: {repoURL: "https://grafana.github.io/helm-charts", chart: "alloy", targetRevision: "1.16.1", helm: {skipCrds: true, values: =~"enableReporting: false"}}
				destination: namespace: "alloy"
			}
		}] @exact()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the traits alone, with no Job, chart or check": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, logs: collect: "selected"}
	expect: {
		components: "crate-alloy": (_crate & {_names: ["pod-logs"]}).out
		components: alloy?:               _|_
		components: "alloy-crds-access"?: _|_
		application: spec: workflow: steps: [{type: "alloy-vector-check" | "alloy-install-check"}] @contains() @not()
	}
}

"the chart is refused below Kubernetes 1.25": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.24.9"}
	expect: error: =~"Kubernetes >=1\\.25\\.0; the cluster is v1\\.24\\.9"
}
