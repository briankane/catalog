import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// grafana-operator/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-grafana-operator"
	spec: components: [{
		properties: {
			objects: [
				for n in ["dashboard", "datasource", "folder", "instance"] {
					kind: "ComponentDefinition"
					metadata: name: "grafana-operator-v1alpha1-\(n)"
					spec: {crate: "grafana-operator", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

"installs grafana-operator 5.26.0 into grafana-operator, its CRDs from the chart's templates": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "grafana-operator": {
			type: "helmchart"
			properties: {
				chart: {source: "grafana-operator", repoURL: "https://grafana.github.io/helm-charts", version: "5.26.0"}
				release: {name: "grafana-operator", namespace: "grafana-operator"}
				values: {
					crds: immutable:     false
					defaultResyncPeriod: "10m"
					serviceMonitor: enabled: false
					dashboard: enabled:      false
					global?:           _|_
					imagePullSecrets?: _|_
					resources?:        _|_
					nodeSelector?:     _|_
				}
			}
		}
		components: "crate-grafana-operator": _crateDefs
		application: spec: policies: [
			{type: "topology", name: "deploy-grafana-operator", properties: clusters: ["local"]},
			{name: "grafana-operator-keep-crds", type: "garbage-collect", properties: rules: [{selector: {componentNames: ["grafana-operator"], resourceTypes: ["CustomResourceDefinition"]}, strategy: "never"}]},
		] @contains()
	}
}

"refuses a chart older than 5.21.1": test.#AddonRender & {
	addon: ".."
	parameter: version: "5.20.0"
	expect: error:      =~"version 5\\.20\\.0 is older than 5\\.21\\.1"
}

"refuses a chart of another major": test.#AddonRender & {
	addon: ".."
	parameter: version: "6.0.0"
	expect: error:      =~"version 6\\.0\\.0 is major 6: this addon has definitions for major 5"
}

"a range within major 5 is taken": test.#AddonRender & {
	addon: ".."
	parameter: version: "~5.26.0"
	expect: components: "grafana-operator": properties: chart: version: "~5.26.0"
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "o11y-system"
	expect: components: "grafana-operator": properties: release: namespace: "o11y-system"
}

"resyncPeriod reaches the operator": test.#AddonRender & {
	addon: ".."
	parameter: resyncPeriod: "2m"
	expect: components: "grafana-operator": properties: values: defaultResyncPeriod: "2m"
}

"refuses a resyncPeriod the operator can't read": test.#AddonRender & {
	addon: ".."
	parameter: resyncPeriod: "2 minutes"
	expect: error: =~"2 minutes"
}

"monitoring adds the ServiceMonitor and the operator's dashboard, labelled for Grafana's discovery": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "grafana-operator": properties: values: {
		serviceMonitor: enabled: true
		dashboard: {enabled: true, labels: {grafana_dashboard: "1"} @exact()}
	}
}

"resources reach the operator": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"}
	expect: components: "grafana-operator": properties: values: resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"} @exact()
}

"pod settings reach the operator": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "infra"
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 10, preference: matchExpressions: [{key: "pool", operator: "In", values: ["infra"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "grafana-operator": properties: values: {
		nodeSelector: pool: "infra"
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 10}]
		priorityClassName: "system-cluster-critical"
	}
}

"imageRegistry and imagePullSecrets reach the image": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["pull"]}
	expect: components: "grafana-operator": properties: values: {
		global: imageRegistry: "registry.example.com"
		imagePullSecrets: [{name: "pull"}] @exact()
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {resyncPeriod: "2m", values: {defaultResyncPeriod: "30m", logging: level: "debug"}}
	expect: components: "grafana-operator": properties: values: {defaultResyncPeriod: "30m", logging: level: "debug"}
}

"flux: a HelmRelease, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "grafana-operator": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://grafana.github.io/helm-charts"
			}, {
				kind: "HelmRelease"
				metadata: name: "grafana-operator"
				spec: {
					targetNamespace: "grafana-operator"
					chart: spec: {chart: "grafana-operator", version: "5.26.0"}
					values: crds: immutable: false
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
		components: "grafana-operator": properties: objects: [{
			kind: "Application"
			metadata: name: "grafana-operator"
			spec: {
				source: {repoURL: "https://grafana.github.io/helm-charts", chart: "grafana-operator", targetRevision: "5.26.0", helm: values: =~"immutable: false"}
				destination: namespace: "grafana-operator"
			}
		}] @exact()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-grafana-operator": _crateDefs
		components: "grafana-operator"?:      _|_
	}
}

"named clusters replace the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["edge-1", "edge-2"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-grafana-operator", properties: clusters: ["edge-1", "edge-2"]}] @contains()
}

"the chart is refused below Kubernetes 1.25": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.24.9"}
	expect: error: =~"Kubernetes >=1\\.25\\.0; the cluster is v1\\.24\\.9"
}

"chartInstall false installs the definitions alone below Kubernetes 1.25": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.24.9"}
	expect: plan: scenarios: "grafana-operator-chart": false
}
