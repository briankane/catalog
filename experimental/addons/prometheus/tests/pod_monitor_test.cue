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

_ray: {
	definition: _pm.definition
	context: {name: "predict", namespace: "ml-team", appName: "ml-platform"}
	workload: {apiVersion: "ray.io/v1", kind: "RayService", metadata: name: "predict"}
}

_headOnly: {action: "keep", sourceLabels: ["__meta_kubernetes_pod_label_ray_io_node_type", "__meta_kubernetes_pod_labelpresent_ray_io_node_type"], regex: "(head);true"}

"additional endpoints on a Ray head's own ports, kept to the head, with the trait's token and labels": test.#TraitRender & _ray & {
	parameter: {
		port:            "metrics"
		podTargetLabels: ["ray.io/cluster"]
		bearerToken: {secret: "ray-token", key: "auth_token"}
		additionalEndpoints: [
			{port: "as-metrics", pods: "ray.io/node-type": "head"},
			{port: "dash-metrics", pods: "ray.io/node-type": "head"},
		]
	}
	expect: outputs: monitor: {
		metadata: name: "predict"
		spec: {
			selector: matchLabels: {"app.oam.dev/component": "predict"} @exact()
			podTargetLabels: ["ray.io/cluster"] @exact()
			podMetricsEndpoints: [{
				port:          "metrics"
				authorization: {type: "Bearer", credentials: {name: "ray-token", key: "auth_token"} @exact()} @exact()
				relabelings?:  _|_
			}, {
				port:          "as-metrics"
				path:          "/metrics"
				scheme:        "http"
				authorization: {type: "Bearer", credentials: {name: "ray-token", key: "auth_token"} @exact()} @exact()
				relabelings: [_headOnly] @exact()
			}, {
				port:          "dash-metrics"
				authorization: {type: "Bearer", credentials: {name: "ray-token", key: "auth_token"} @exact()} @exact()
				relabelings: [_headOnly] @exact()
			}] @exact()
		}
	}
}

"an additional endpoint takes what it leaves out from the trait": test.#TraitRender & _pm & {
	parameter: {port: "metrics", path: "/stats", interval: "15s", timeout: "5s", scheme: "https", insecureSkipVerify: true, additionalEndpoints: [{port: 9100}]}
	expect: outputs: monitor: spec: podMetricsEndpoints: [_, {
		portNumber:    9100
		port?:         _|_
		path:          "/stats"
		interval:      "15s"
		scrapeTimeout: "5s"
		scheme:        "https"
		tlsConfig: {insecureSkipVerify: true} @exact()
		relabelings?: _|_
		basicAuth?:   _|_
	}]
}

"an additional endpoint's own settings win over the trait's": test.#TraitRender & _pm & {
	parameter: {port: "metrics", interval: "15s", bearerToken: secret: "app-token", additionalEndpoints: [{port: "admin", path: "/admin/metrics", interval: "1m", basicAuth: secret: "admin"}]}
	expect: outputs: monitor: spec: podMetricsEndpoints: [{authorization: credentials: name: "app-token"}, {
		port:     "admin"
		path:     "/admin/metrics"
		interval: "1m"
		basicAuth: {
			username: {name: "admin", key: "username"} @exact()
			password: {name: "admin", key: "password"} @exact()
		} @exact()
		authorization?: _|_
	}]
}

"an additional endpoint's podTargetLabels label only its own series": test.#TraitRender & _pm & {
	parameter: {port: "metrics", additionalEndpoints: [{port: "admin", podTargetLabels: ["app.kubernetes.io/version"]}]}
	expect: outputs: monitor: spec: {
		podTargetLabels?: _|_
		podMetricsEndpoints: [{relabelings?: _|_}, {relabelings: [{sourceLabels: ["__meta_kubernetes_pod_label_app_kubernetes_io_version"], targetLabel: "app_kubernetes_io_version", action?: _|_}] @exact()}]
	}
}

"each pod label keeps its own rule, in name order, its value matched as written": test.#TraitRender & _pm & {
	parameter: {port: "metrics", additionalEndpoints: [{port: "admin", pods: {tier: "v1.2", "example.com/role": "leader"}}]}
	expect: outputs: monitor: spec: podMetricsEndpoints: [_, {relabelings: [
		{action: "keep", sourceLabels: ["__meta_kubernetes_pod_label_example_com_role", "__meta_kubernetes_pod_labelpresent_example_com_role"], regex: "(leader);true"},
		{action: "keep", sourceLabels: ["__meta_kubernetes_pod_label_tier", "__meta_kubernetes_pod_labelpresent_tier"], regex: "(v1\\.2);true"},
	] @exact()}]
}

"refuses basic auth and a bearer token together on an additional endpoint": test.#TraitRender & _pm & {
	parameter: {port: "metrics", additionalEndpoints: [{port: "admin", basicAuth: secret: "a", bearerToken: secret: "b"}]}
	expect: error: =~"additionalEndpoints: admin: give basicAuth or bearerToken, not both"
}

"refuses an additional endpoint scraping the trait's port and path again": test.#TraitRender & _pm & {
	parameter: {port: "metrics", additionalEndpoints: [{port: "metrics", pods: app: "x"}]}
	expect: error: =~"additionalEndpoints: metrics at /metrics is scraped twice"
}

"refuses two additional endpoints on the same port and path": test.#TraitRender & _pm & {
	parameter: {port: "metrics", additionalEndpoints: [{port: 9100}, {port: 9100, path: "/metrics"}]}
	expect: error: =~"additionalEndpoints: 9100 at /metrics is scraped twice"
}

"refuses an additional endpoint pod label that isn't a label name": test.#TraitRender & _pm & {
	parameter: {port: "metrics", additionalEndpoints: [{port: "admin", pods: "not a label": "x"}]}
	expect: error: =~"pods"
}

"refuses an additional endpoint pod label value that isn't a label value": test.#TraitRender & _pm & {
	parameter: {port: "metrics", additionalEndpoints: [{port: "admin", pods: role: "a|b"}]}
	expect: error: =~"pods"
}

"the status names every endpoint, and the pods each is kept to": test.#TraitStatus & _ray & {
	parameter: {port: "metrics", additionalEndpoints: [{port: "as-metrics", pods: "ray.io/node-type": "head"}, {port: "dash-metrics", pods: "ray.io/node-type": "head"}]}
	observed: outputs: monitor: status: bindings: [{group: "monitoring.coreos.com", resource: "prometheuses", name: "prometheus", namespace: "monitoring", conditions: [{type: "Accepted", status: "True", lastTransitionTime: "2026-12-11T10:00:00Z"}]}]
	expect: {
		healthy: true
		message: "Scraped on ports metrics, as-metrics (ray.io/node-type=head only) and dash-metrics (ray.io/node-type=head only) at /metrics by Prometheus monitoring/prometheus"
		details: {port: "metrics", path: "/metrics", ports: "metrics,as-metrics,dash-metrics"}
	}
}

"the status names each endpoint's path when they differ": test.#TraitStatus & _pm & {
	parameter: {port: "metrics", additionalEndpoints: [{port: 9100, path: "/admin/metrics"}]}
	observed: outputs: monitor: status: bindings: [{group: "monitoring.coreos.com", resource: "prometheuses", name: "prometheus", namespace: "monitoring", conditions: [{type: "Accepted", status: "True", lastTransitionTime: "2026-12-11T10:00:00Z"}]}]
	expect: message: "Scraped on ports metrics at /metrics and 9100 at /admin/metrics by Prometheus monitoring/prometheus"
}
