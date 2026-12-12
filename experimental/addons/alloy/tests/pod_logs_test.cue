import "vela/test"

_podLogs: {
	definition: "../crates/alloy/v1alpha1/definitions/pod-logs"
	context: {name: "shop", appName: "storefront", namespace: "team-web"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop", spec: template: spec: containers: [{name: "shop", image: "shop:1.0"}]}
}

// The PodLogs the trait writes, for the component's own pods in its own namespace.
_selected: {
	apiVersion: "monitoring.grafana.com/v1alpha2"
	kind:       "PodLogs"
	metadata: {name: "shop", namespace: "team-web"}
	spec: {
		selector: matchLabels: {"app.oam.dev/name": "storefront", "app.oam.dev/component": "shop"} @exact()
		namespaceSelector: matchLabels: {"kubernetes.io/metadata.name": "team-web"} @exact()
	}
}

"sends the component's pods' logs as job namespace/component": test.#TraitRender & _podLogs & {
	parameter: {}
	expect: outputs: "pod-logs": _selected & {spec: relabelings: [{action: "replace", targetLabel: "job", replacement: "team-web/shop"}] @exact()}
}

"adds static labels, and names the job": test.#TraitRender & _podLogs & {
	parameter: {job: "web", labels: [{name: "team", value: "web"}, {name: "tier", value: "front"}]}
	expect: outputs: "pod-logs": spec: relabelings: [
		{action: "replace", targetLabel: "job", replacement: "web"},
		{action: "replace", targetLabel: "team", replacement: "web"},
		{action: "replace", targetLabel: "tier", replacement: "front"},
	] @exact()
}

"keeps only the containers named": test.#TraitRender & _podLogs & {
	parameter: containers: ["shop", "proxy"]
	expect: outputs: "pod-logs": spec: relabelings: [_, {action: "keep", sourceLabels: ["__meta_kubernetes_pod_container_name"], regex: "shop|proxy"}] @exact()
}

"refuses a label Alloy sets from the pod itself": test.#TraitRender & _podLogs & {
	parameter: labels: [{name: "namespace", value: "team-b"}]
	expect: error: =~"labels: namespace is set by Alloy from the pod, as are pod, container, app, job and cluster"
}

"refuses a label naming the cluster": test.#TraitRender & _podLogs & {
	parameter: labels: [{name: "cluster", value: "prod"}]
	expect: error: =~"labels: cluster is set by Alloy"
}

"refuses a label name Loki can't take": test.#TraitRender & _podLogs & {
	parameter: labels: [{name: "team-name", value: "web"}]
	expect: error: =~"labels"
}

"refuses a label Alloy keeps for itself": test.#TraitRender & _podLogs & {
	parameter: labels: [{name: "__path__", value: "/etc/shadow"}]
	expect: error: =~"labels"
}

"says where the logs go, and as which job": test.#TraitStatus & _podLogs & {
	parameter: labels: [{name: "team", value: "web"}]
	observed: outputs: "pod-logs": _selected
	expect: {
		healthy: true
		message: "Logs from shop's pods to Loki as job=team-web/shop"
		details: {job: "team-web/shop", labels: "team=web"}
	}
}
