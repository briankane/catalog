import "vela/test"

_pm: {
	definition: "../crates/prometheus/v1alpha1/definitions/pod-monitor"
	context: {name: "worker", namespace: "shop", appName: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "worker"}
}

"a PodMonitor on the component's pods, by a port name": test.#TraitRender & _pm & {
	parameter: port: "metrics"
	expect: outputs: monitor: {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: name: "worker"
		spec: {
			selector: matchLabels: {"app.oam.dev/component": "worker"} @exact()
			podMetricsEndpoints: [{port: "metrics", path: "/metrics", scheme: "http", portNumber?: _|_, interval?: _|_, tlsConfig?: _|_}] @exact()
		} @exact()
	}
}

"a port number goes in portNumber": test.#TraitRender & _pm & {
	parameter: port: 9090
	expect: outputs: monitor: spec: podMetricsEndpoints: [{portNumber: 9090, port?: _|_}]
}

"refuses a port number out of range": test.#TraitRender & _pm & {
	parameter: port: 70000
	expect: error:   =~"port"
}

"selector replaces the component's label": test.#TraitRender & _pm & {
	parameter: {port: "metrics", selector: app: "batch"}
	expect: outputs: monitor: spec: selector: matchLabels: {app: "batch"} @exact()
}

"the status names a port number too": test.#TraitStatus & _pm & {
	parameter: port: 9090
	observed: outputs: monitor: status: bindings: [{group: "monitoring.coreos.com", resource: "prometheuses", name: "prometheus", namespace: "monitoring", conditions: [{type: "Accepted", status: "True", lastTransitionTime: "2026-12-11T10:00:00Z"}]}]
	expect: {
		healthy: true
		message: "Scraped on port 9090 at /metrics by Prometheus monitoring/prometheus"
		details: port: "9090"
	}
}

"podTargetLabels copies pod labels onto the series, as KubeRay's dashboards read ray_io_cluster": test.#TraitRender & {
	definition: _pm.definition
	context: {name: "lab", namespace: "ml-team", appName: "ml-platform"}
	workload: {apiVersion: "ray.io/v1", kind: "RayCluster", metadata: name: "lab"}
	parameter: {port: "metrics", selector: "ray.io/is-ray-node": "yes", podTargetLabels: ["ray.io/cluster"]}
	expect: outputs: monitor: spec: {
		selector: {
			matchLabels: {"ray.io/is-ray-node": "yes"} @exact()
		}
		podTargetLabels: ["ray.io/cluster"] @exact()
	}
}

"no podTargetLabels by default": test.#TraitRender & _pm & {
	parameter: port: "metrics"
	expect: outputs: monitor: spec: podTargetLabels?: _|_
}

"refuses a podTargetLabels entry that isn't a label name": test.#TraitRender & _pm & {
	parameter: {port: "metrics", podTargetLabels: ["not a label"]}
	expect: error: =~"podTargetLabels"
}

"a bearer token from a Secret, by name only": test.#TraitRender & _pm & {
	parameter: {port: "metrics", bearerToken: {secret: "ray-token", key: "auth_token"}}
	expect: outputs: monitor: spec: podMetricsEndpoints: [{
		authorization: {type: "Bearer", credentials: {name: "ray-token", key: "auth_token"} @exact()} @exact()
		basicAuth?: _|_
	}]
}

"a bearer token's key defaults to token": test.#TraitRender & _pm & {
	parameter: {port: "metrics", bearerToken: secret: "exporter"}
	expect: outputs: monitor: spec: podMetricsEndpoints: [{authorization: {
		credentials: {name: "exporter", key: "token"} @exact()
	}}]
}

"basic auth from a Secret, by name only": test.#TraitRender & _pm & {
	parameter: {port: "metrics", basicAuth: secret: "exporter"}
	expect: outputs: monitor: spec: podMetricsEndpoints: [{
		basicAuth: {
			username: {name: "exporter", key: "username"} @exact()
			password: {name: "exporter", key: "password"} @exact()
		} @exact()
		authorization?: _|_
	}]
}

"refuses basic auth and a bearer token together": test.#TraitRender & _pm & {
	parameter: {port: "metrics", basicAuth: secret: "a", bearerToken: secret: "b"}
	expect: error: =~"give basicAuth or bearerToken, not both"
}
