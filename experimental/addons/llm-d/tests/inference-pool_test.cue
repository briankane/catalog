import "vela/test"

// Rendering the router chart pulls it, so helm.#Render is mocked with what llm-d-router-standalone v1.1.0 renders
// for a pool named qwen in ml.
_pool: {
	definition: "../crates/llm-d/v1alpha1/definitions/inference-pool"
	context: {name: "qwen", appName: "chat", namespace: "ml"}
	_resources: *[
		{apiVersion: "v1", kind: "ServiceAccount", metadata: {name: "qwen-epp", namespace: "ml"}},
		{apiVersion: "v1", kind: "ConfigMap", metadata: {name: "qwen-epp", namespace: "ml"}},
		{apiVersion: "v1", kind: "ConfigMap", metadata: {name: "qwen-envoy", namespace: "ml"}},
		{apiVersion: "v1", kind: "Service", metadata: {name: "qwen-epp", namespace: "ml"}},
		{apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "qwen-epp", namespace: "ml"}},
		{apiVersion: "inference.networking.k8s.io/v1", kind: "InferencePool", metadata: {name: "qwen", namespace: "ml"}, spec: {
			targetPorts: [{number: 8000}]
			selector: matchLabels: "llm-d.ai/pool": "qwen"
			endpointPickerRef: {name: "qwen-epp", port: number: 9002, failureMode: "FailOpen"}
		}},
	] | [...]
	mocks: "vela/helm": "#Render": $returns: resources: _resources
}

// The values every standalone pool gives the chart, before any choice.
_standalone: router: {
	modelServers: {matchLabels: {"llm-d.ai/pool": "qwen"} @exact(), targetPorts: [{number: 8000}] @exact()}
	extraServicePorts: [{name: "http", port: 80, protocol: "TCP", targetPort: 8081}] @exact()
	epp: {
		image: {registry: "ghcr.io/llm-d", repository: "llm-d-router-endpoint-picker", tag: "v1.1.0"} @exact()
		replicas: 1
		haMode:   "all-active"
		resources: {requests: {cpu: "500m", memory: "512Mi"} @exact(), limits: {memory: "512Mi"} @exact()}
		pluginsConfigFile?:   _|_
		pluginsCustomConfig?: _|_
	}
	proxy: resources: {requests: {cpu: "200m", memory: "256Mi"} @exact(), limits: {memory: "256Mi"} @exact()}
	monitoring: prometheus: {enabled: false, auth: enabled: false}
	inferencePool: failureMode: "FailOpen"
	inferenceObjectives: [] @exact()
}

"a standalone pool renders llm-d's router chart at its release, values designed and nothing more": test.#ComponentRender & _pool & {
	parameter: {}
	expect: calls: "vela/helm": "#Render": [{$params: {
		chart: {source: "oci://ghcr.io/llm-d/charts/llm-d-router-standalone", version: "v1.1.0"} @exact()
		release: {name: "qwen", namespace: "ml"}
		values: _standalone
		options: {includeCRDs: false, createNamespace: false, cache: key: "chat-qwen"}
		context: {appName: "chat", appNamespace: "ml", name: "qwen", namespace: "ml"}
	}}]
}

"the values carry exactly the router's fields the definition designs": test.#ComponentRender & _pool & {
	parameter: {}
	expect: calls: "vela/helm": "#Render": [{$params: values: {
		router: {
			modelServers:        _
			extraServicePorts:   _
			epp:                 _
			proxy:               _
			monitoring:          _
			inferencePool:       _
			inferenceObjectives: _
		} @exact()
	} @exact()}]
}

"its output is the InferencePool the chart renders, marked with its mode and scheduling; the rest are outputs": test.#ComponentRender & _pool & {
	parameter: {}
	expect: {
		output: {
			apiVersion: "inference.networking.k8s.io/v1"
			kind:       "InferencePool"
			metadata: {name: "qwen", annotations: {"llm-d.ai/mode": "standalone", "llm-d.ai/scheduling": "load-aware"}}
			spec: endpointPickerRef: name: "qwen-epp"
		}
		outputs: {
			"serviceaccount-qwen-epp": kind: "ServiceAccount"
			"configmap-qwen-epp": kind:      "ConfigMap"
			"configmap-qwen-envoy": kind:    "ConfigMap"
			"service-qwen-epp": kind:        "Service"
			"deployment-qwen-epp": kind:     "Deployment"
			"qwen-epp-ingress": kind:        "NetworkPolicy"
		} @exact()
	}
}

"a chart that renders no InferencePool for the pool is refused": test.#ComponentRender & _pool & {
	_resources: [{apiVersion: "apps/v1", kind: "Deployment", metadata: name: "qwen-epp"}]
	parameter: {}
	expect: error: =~"the llm-d-router-standalone chart rendered no InferencePool qwen"
}

"release 1.0.0 renders the 1.0.0 chart and endpoint picker": test.#ComponentRender & _pool & {
	parameter: release: "1.0.0"
	expect: calls: "vela/helm": "#Render": [{$params: {
		chart: version: "v1.0.0"
		values: router: epp: image: tag: "v1.0.0"
	}}]
}

"a mirror replaces the chart repository and the image registry": test.#ComponentRender & _pool & {
	parameter: {chartRepository: "oci://registry.example.com/llm-d/charts/", images: {registry: "registry.example.com/llm-d", endpointPickerTag: "v1.1.0-patched"}, imagePullSecrets: ["mirror"]}
	expect: calls: "vela/helm": "#Render": [{$params: {
		chart: source: "oci://registry.example.com/llm-d/charts/llm-d-router-standalone"
		values: router: {
			epp: image: {registry: "registry.example.com/llm-d", tag: "v1.1.0-patched"}
			imagePullSecrets: [{name: "mirror"}] @exact()
		}
	}}]
}

"a chart repository that isn't oci or http is refused": test.#ComponentRender & _pool & {
	parameter: chartRepository: "ghcr.io/llm-d/charts"
	expect: error: =~"chartRepository"
}

"resources and replicas size the endpoint picker and its proxy": test.#ComponentRender & _pool & {
	parameter: {replicas: 2, failureMode: "FailClose", resources: {endpointPicker: {cpu: "2", memory: "2Gi"}, proxy: {cpu: "1", memory: "1Gi"}}}
	expect: calls: "vela/helm": "#Render": [{$params: values: router: {
		epp: {replicas: 2, resources: {requests: {cpu: "2", memory: "2Gi"}, limits: memory: "2Gi"}}
		proxy: resources: {requests: {cpu: "1", memory: "1Gi"}, limits: memory: "1Gi"}
		inferencePool: failureMode: "FailClose"
	}}]
}

// --- scheduling ---

"prefix-cache scheduling gives the endpoint picker llm-d's optimized baseline": test.#ComponentRender & _pool & {
	parameter: scheduling: "prefix-cache"
	expect: {
		output: metadata: annotations: "llm-d.ai/scheduling": "prefix-cache"
		calls: "vela/helm": "#Render": [{$params: values: router: epp: {
			pluginsConfigFile: "prefix-cache.yaml"
			pluginsCustomConfig: {"prefix-cache.yaml": """
				apiVersion: llm-d.ai/v1
				kind: EndpointPickerConfig
				plugins:
				  - type: approx-prefix-cache-producer
				  - type: inflight-load-producer
				  - type: prefix-cache-affinity-filter
				  - type: token-load-scorer
				schedulingProfiles:
				  - name: default
				    plugins:
				      - pluginRef: prefix-cache-affinity-filter
				      - pluginRef: token-load-scorer

				"""} @exact()
		}}]
	}
}

"random scheduling picks any model server": test.#ComponentRender & _pool & {
	parameter: scheduling: "random"
	expect: calls: "vela/helm": "#Render": [{$params: values: router: epp: {
		pluginsConfigFile: "random.yaml"
		pluginsCustomConfig: "random.yaml": =~"(?s)plugins:\n  - type: random-picker\nschedulingProfiles:\n  - name: default\n    plugins:\n      - pluginRef: random-picker\n"
	}}]
}

"prefill-decode scheduling runs a prefill profile ahead of the decode one": test.#ComponentRender & _pool & {
	parameter: scheduling: "prefill-decode"
	expect: calls: "vela/helm": "#Render": [{$params: values: router: epp: {
		pluginsConfigFile: "prefill-decode.yaml"
		pluginsCustomConfig: "prefill-decode.yaml": =~"type: disagg-profile-handler\n    parameters:\n      deciders:\n        prefill: always-disagg-pd-decider" & =~"  - name: prefill\n    plugins:\n      - pluginRef: prefill-filter" & =~"  - name: decode\n    plugins:\n      - pluginRef: decode-filter\n      - pluginRef: active-request-scorer\n      - pluginRef: max-score-picker"
	}}]
}

// --- objectives ---

"objectives become the router's InferenceObjectives": test.#ComponentRender & _pool & {
	parameter: objectives: [{name: "interactive", priority: 10}, {name: "batch", priority: -1}]
	expect: calls: "vela/helm": "#Render": [{$params: values: router: inferenceObjectives: [{name: "interactive", priority: 10}, {name: "batch", priority: -1}] @exact()}]
}

"an objective listed twice is refused": test.#ComponentRender & _pool & {
	parameter: objectives: [{name: "interactive", priority: 10}, {name: "interactive", priority: 1}]
	expect: error: =~"objective interactive is listed twice"
}

// --- gateway mode ---

"gateway mode renders the gateway chart, with no proxy of its own": test.#ComponentRender & _pool & {
	parameter: {mode: "gateway", gatewayNamespace: "envoy-gateway-system"}
	expect: {
		output: metadata: annotations: "llm-d.ai/mode": "gateway"
		calls: "vela/helm": "#Render": [{$params: {
			chart: source: "oci://ghcr.io/llm-d/charts/llm-d-router-gateway"
			values: {
				provider: name: "none"
				router: {
					extraServicePorts?: _|_
					proxy?:             _|_
				}
			}
		}}]
	}
}

"gateway mode names its provider": test.#ComponentRender & _pool & {
	parameter: {mode: "gateway", provider: "istio"}
	expect: calls: "vela/helm": "#Render": [{$params: values: provider: {name: "istio"} @exact()}]
}

"a provider on a standalone pool is refused": test.#ComponentRender & _pool & {
	parameter: provider: "istio"
	expect: error: =~"provider is for mode gateway"
}

"a gatewayNamespace on a standalone pool is refused": test.#ComponentRender & _pool & {
	parameter: gatewayNamespace: "envoy-gateway-system"
	expect: error: =~"gatewayNamespace is for mode gateway"
}

// --- the NetworkPolicy ---

"a standalone endpoint picker takes requests on its proxy's port from anyone, its metrics from its namespace": test.#ComponentRender & _pool & {
	parameter: {}
	expect: outputs: "qwen-epp-ingress": {
		apiVersion: "networking.k8s.io/v1"
		kind:       "NetworkPolicy"
		metadata: name: "qwen-epp"
		spec: {
			podSelector: matchLabels: {"llm-d-router-gateway": "qwen-epp"} @exact()
			policyTypes: ["Ingress"]
			ingress: [
				{ports: [{port: 8081, protocol: "TCP"}] @exact(), from?: _|_},
				{from: [{podSelector: {} @exact()}] @exact(), ports: [{port: 9090, protocol: "TCP"}] @exact()},
			] @exact()
		}
	}
}

"in gateway mode its ext-proc port takes the Gateway's namespace alone": test.#ComponentRender & _pool & {
	parameter: {mode: "gateway", gatewayNamespace: "envoy-gateway-system"}
	expect: outputs: "qwen-epp-ingress": spec: ingress: [
		{from: [{namespaceSelector: matchLabels: {"kubernetes.io/metadata.name": "envoy-gateway-system"} @exact()}] @exact(), ports: [{port: 9002, protocol: "TCP"}] @exact()},
		{ports: [{port: 9090}]},
	] @exact()
}

"in gateway mode with no gatewayNamespace any namespace reaches its ext-proc port": test.#ComponentRender & _pool & {
	parameter: mode: "gateway"
	expect: outputs: "qwen-epp-ingress": spec: ingress: [
		{from: [{namespaceSelector: {} @exact()}] @exact(), ports: [{port: 9002}]},
		_,
	] @exact()
}

// --- status ---

_eppReady: {metadata: {name: "qwen-epp", generation: 1}, spec: replicas: 1, status: {observedGeneration: 1, availableReplicas: 1}}

"a standalone pool is healthy once its endpoint picker is available, giving its endpoint": test.#ComponentStatus & _pool & {
	parameter: {}
	observed: {
		output: metadata: {namespace: "ml", annotations: {"llm-d.ai/mode": "standalone", "llm-d.ai/scheduling": "load-aware"}}
		outputs: "deployment-qwen-epp": _eppReady
	}
	expect: {
		healthy: true
		message: "routing, at http://qwen-epp.ml.svc/v1"
		details: {mode: "standalone", scheduling: "load-aware", endpoint: "http://qwen-epp.ml.svc/v1"}
	}
}

"not healthy while the endpoint picker isn't available": test.#ComponentStatus & _pool & {
	parameter: {}
	observed: outputs: "deployment-qwen-epp": {metadata: name: "qwen-epp", spec: replicas: 1, status: availableReplicas: 0}
	expect: {healthy: false, message: "endpoint picker 0/1 available"}
}

"a gateway pool waits for an HTTPRoute on a Gateway": test.#ComponentStatus & _pool & {
	parameter: mode: "gateway"
	observed: {
		output: metadata: annotations: "llm-d.ai/mode": "gateway"
		outputs: "deployment-qwen-epp": _eppReady
	}
	expect: {healthy: false, message: "routing ready, waiting for an HTTPRoute on a Gateway to name the pool"}
}

"a gateway pool is healthy once a Gateway accepts it and reaches its endpoint picker": test.#ComponentStatus & _pool & {
	parameter: mode: "gateway"
	observed: {
		output: {
			metadata: annotations: "llm-d.ai/mode": "gateway"
			status: parents: [{parentRef: {kind: "Gateway", name: "inference"}, conditions: [{type: "Accepted", status: "True"}, {type: "ResolvedRefs", status: "True"}]}]
		}
		outputs: "deployment-qwen-epp": _eppReady
	}
	expect: {healthy: true, message: "routing through 1 Gateway(s)", details: {mode: "gateway", endpoint?: _|_}}
}

"a gateway that can't reach the endpoint picker says so": test.#ComponentStatus & _pool & {
	parameter: mode: "gateway"
	observed: {
		output: {
			metadata: annotations: "llm-d.ai/mode": "gateway"
			status: parents: [{conditions: [{type: "Accepted", status: "True"}, {type: "ResolvedRefs", status: "False", reason: "InvalidExtensionRef", message: "Service qwen-epp not found"}]}]
		}
		outputs: "deployment-qwen-epp": _eppReady
	}
	expect: {healthy: false, message: "the endpoint picker isn't reachable from the Gateway, InvalidExtensionRef: Service qwen-epp not found"}
}

"every endpoint picker is active, so a rollout surges and more replicas are all ready": test.#ComponentRender & _pool & {
	parameter: replicas: 2
	expect: calls: "vela/helm": "#Render": [{$params: values: router: epp: {replicas: 2, haMode: "all-active"}}]
}
