import "vela/test"

_repo: "https://prometheus-community.github.io/helm-charts"

// KubeVela's Application labels on each workload kind's kube_<kind>_labels series.
_appAllowlist: [
	"deployments=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
	"statefulsets=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
	"daemonsets=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
	"jobs=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
	"cronjobs=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
	"pods=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
]

"installs kube-state-metrics 9.2.0 into o11y-system on every cluster, without Secrets, scraped through annotations": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "kube-state-metrics": {
			type: "helmchart"
			properties: {
				chart: {source: "kube-state-metrics", repoURL: _repo, version: "9.2.0"} @exact()
				release: {name: "kube-state-metrics", namespace: "o11y-system"} @exact()
				values: {
					fullnameOverride: "kube-state-metrics"
					image: {pullPolicy: "IfNotPresent"} @exact()
					prometheusScrape: true
					service: {annotations: {"prometheus.io/port": "8080", "prometheus.io/path": "/metrics"} @exact()} @exact()
					prometheus: {monitor: {enabled: false} @exact()} @exact()
					collectorsExclude: ["secrets"] @exact()
					metricLabelsAllowlist: _appAllowlist @exact()
					resources: {requests: {cpu: "10m", memory: "64Mi"} @exact()} @exact()
					namespaces?:        _|_
					nodeSelector?:      _|_
					tolerations?:       _|_
					affinity?:          _|_
					priorityClassName?: _|_
					imagePullSecrets?:  _|_
					kubeRBACProxy?:     _|_
					replicas?:          _|_
				} @exact()
			}
		}
		components: "kube-state-metrics-migrations"?: _|_
		application: spec: {
			policies: [
				{type: "take-over", name: "kube-state-metrics-take-over", properties: rules: [
					{selector: {componentNames: ["kube-state-metrics"], resourceTypes: ["ConfigMap"], resourceNames: ["kube-state-metrics-helm-release"]} @exact()},
				] @exact()},
				{type: "override", name: "kube-state-metrics-components", properties: selector: ["kube-state-metrics"]},
				{type: "topology", name: "deploy-kube-state-metrics", properties: {clusterLabelSelector: {}} @exact()},
				{type: "garbage-collect", name: "kube-state-metrics-keep-0x", properties: rules: [{selector: componentNames: ["addon-kube-state-metrics-ns"], propagation: "orphan"}]},
			] @exact()
			workflow: steps: [
				{name: "install-owners"},
				{name: "deploy-deploy-kube-state-metrics", type: "deploy", properties: policies: ["kube-state-metrics-components", "deploy-kube-state-metrics"]},
			] @exact()
		}
	}
}

"chartInstall false installs nothing": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "kube-state-metrics"?: _|_
		application: spec: components: [] @exact()
	}
}

"installWith flux installs through a HelmRelease, then waits for it": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "kube-state-metrics": {
			type: "k8s-objects"
			properties: objects: [{kind: "HelmRepository"}, {
				kind: "HelmRelease"
				spec: {
					releaseName:     "kube-state-metrics"
					targetNamespace: "o11y-system"
					chart: spec: {chart: "kube-state-metrics", version: "9.2.0"}
					values: {fullnameOverride: "kube-state-metrics", collectorsExclude: ["secrets"]}
				}
			}]
		}
		application: spec: workflow: steps: [{name: "install-ready", type: "kube-state-metrics-install-check", properties: {check: "ready", installWith: "flux"}}] @contains()
		plan: {scenarios: {flux: true, argo: false}, dependencies: [{name: "fluxcd", version: ">=4.0.0"}]}
	}
}

"installWith argo installs through an Argo CD Application, then waits for it": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "kube-state-metrics": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "Application"
				metadata: namespace: "argocd"
				spec: source: {repoURL: _repo, chart: "kube-state-metrics", targetRevision: "9.2.0", helm: releaseName: "kube-state-metrics"}
			}]
		}
		application: spec: workflow: steps: [{name: "install-ready", properties: installWith: "argo"}] @contains()
		plan: {scenarios: {flux: false, argo: true}, dependencies: [{name: "argocd", version: ">=1.0.0"}]}
	}
}

"version takes another chart in major 9": test.#AddonRender & {
	addon: ".."
	parameter: version: "9.0.0"
	expect: components: "kube-state-metrics": properties: chart: version: "9.0.0"
}

"version takes a range within major 9": test.#AddonRender & {
	addon: ".."
	parameter: version: "^9.1.0"
	expect: components: "kube-state-metrics": properties: chart: version: "^9.1.0"
}

"a chart below 9.0.0 is refused: it scheduled on any node's OS": test.#AddonRender & {
	addon: ".."
	parameter: version: "8.0.0"
	expect: error: =~"version 8.0.0 is major 8"
}

"a new chart major is refused until an addon release takes it": test.#AddonRender & {
	addon: ".."
	parameter: version: "10.0.0"
	expect: error: =~"version 10.0.0 is major 10"
}

"an unbounded range is refused": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=9.0.0"
	expect: error: =~"version >=9.0.0 has no upper bound"
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "monitoring"
	expect: components: "kube-state-metrics": properties: release: namespace: "monitoring"
}

"clusters names the clusters to run on": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "spoke-eu"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-kube-state-metrics", properties: {clusters: ["local", "spoke-eu"]} @exact()}] @contains()
}

"monitoring swaps the scrape annotations for a ServiceMonitor that keeps the series' own labels": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "kube-state-metrics": properties: values: {
		prometheusScrape: false
		prometheus: {monitor: {enabled: true, honorLabels: true} @exact()} @exact()
		service?: _|_
	}
}

"applicationLabels false carries no labels": test.#AddonRender & {
	addon: ".."
	parameter: applicationLabels: false
	expect: components: "kube-state-metrics": properties: values: metricLabelsAllowlist?: _|_
}

"labels add to a workload kind's Application labels, and give a new kind its own entry": test.#AddonRender & {
	addon: ".."
	parameter: labels: [{kind: "pods", names: ["team", "app.oam.dev/name"]}, {kind: "namespaces", names: ["team"]}, {kind: "namespaces", names: ["tier"]}]
	expect: components: "kube-state-metrics": properties: values: metricLabelsAllowlist: [
		"deployments=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
		"statefulsets=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
		"daemonsets=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
		"jobs=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
		"cronjobs=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component]",
		"pods=[app.oam.dev/name,app.oam.dev/namespace,app.oam.dev/component,team]",
		"namespaces=[team,tier]",
	] @exact()
}

"labels alone, with applicationLabels false": test.#AddonRender & {
	addon: ".."
	parameter: {applicationLabels: false, labels: [{kind: "pods", names: ["team"]}]}
	expect: components: "kube-state-metrics": properties: values: metricLabelsAllowlist: ["pods=[team]"] @exact()
}

"labels refuses *, naming its cost": test.#AddonRender & {
	addon: ".."
	parameter: labels: [{kind: "pods", names: ["*"]}]
	expect: error: =~"labels: pods names \\*, which carries every label of every pods object"
}

"labels refuses what isn't a label name": test.#AddonRender & {
	addon: ".."
	parameter: labels: [{kind: "pods", names: ["team,tier"]}]
	expect: error: =~"labels: team,tier on pods is not a label name"
}

"labels refuses a kind kube-state-metrics has no collector for": test.#AddonRender & {
	addon: ".."
	parameter: labels: [{kind: "widgets", names: ["team"]}]
	expect: error: =~"widgets"
}

"secretMetrics turns the Secrets collector back on, and with it the ClusterRole's Secrets rule": test.#AddonRender & {
	addon: ".."
	parameter: secretMetrics: true
	expect: components: "kube-state-metrics": properties: values: collectorsExclude?: _|_
}

"namespaces watches only those": test.#AddonRender & {
	addon: ".."
	parameter: namespaces: ["shop", "payments"]
	expect: components: "kube-state-metrics": properties: values: namespaces: "shop,payments"
}

"resources replaces the default requests whole": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "50m", memory: "128Mi"}, limits: memory: "512Mi"}
	expect: components: "kube-state-metrics": properties: values: resources: {requests: {cpu: "50m", memory: "128Mi"} @exact(), limits: {memory: "512Mi"} @exact()} @exact()
}

"a malformed CPU is refused": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: cpu: "fast"
	expect: error: =~"fast"
}

"nodeSelector, tolerations, affinity and priorityClassName reach the pod": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: "node-role.kubernetes.io/infra": "true"
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["amd64"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "kube-state-metrics": properties: values: {
		nodeSelector: {"node-role.kubernetes.io/infra": "true"} @exact()
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}] @exact()
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["amd64"]}]}]
		priorityClassName: "system-cluster-critical"
	}
}

"imagePullPolicy reaches the image": test.#AddonRender & {
	addon: ".."
	parameter: imagePullPolicy: "Always"
	expect: components: "kube-state-metrics": properties: values: image: pullPolicy: "Always"
}

"imageRegistry moves kube-state-metrics' image and kube-rbac-proxy's": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com/"
	expect: components: "kube-state-metrics": properties: values: {
		image: {pullPolicy: "IfNotPresent", registry: "registry.example.com"} @exact()
		kubeRBACProxy: {image: {registry: "registry.example.com"} @exact()} @exact()
	}
}

"imagePullSecrets name the Secrets": test.#AddonRender & {
	addon: ".."
	parameter: imagePullSecrets: ["pull"]
	expect: components: "kube-state-metrics": properties: values: imagePullSecrets: [{name: "pull"}] @exact()
}

"values win over what the parameters set": test.#AddonRender & {
	addon: ".."
	parameter: values: {
		collectorsExclude: ["secrets", "leases"]
		metricLabelsAllowlist: ["pods=[team]"]
		replicas: 2
	}
	expect: components: "kube-state-metrics": properties: values: {
		collectorsExclude: ["secrets", "leases"] @exact()
		metricLabelsAllowlist: ["pods=[team]"] @exact()
		replicas: 2
	}
}
