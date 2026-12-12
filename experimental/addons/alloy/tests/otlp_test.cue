import "vela/test"

_otlp: {
	definition: "../crates/alloy/v1alpha1/definitions/otlp"
	context: {name: "shop", appName: "storefront", namespace: "team-web"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop", spec: template: spec: containers: [{name: "shop", image: "shop:1.0"}, {name: "proxy", image: "envoy:1.0"}]}
}

_env: {
	_endpoint: *"http://alloy.alloy.svc:4317" | string
	_protocol: *"grpc" | string
	_service:  *"shop" | string
	out: [
		{name: "OTEL_EXPORTER_OTLP_ENDPOINT", value: _endpoint},
		{name: "OTEL_EXPORTER_OTLP_PROTOCOL", value: _protocol},
		{name: "OTEL_SERVICE_NAME", value: _service},
		{name: "OTEL_RESOURCE_ATTRIBUTES", value: "service.namespace=storefront"},
		{name: "OTEL_TRACES_EXPORTER", value: "otlp"},
		{name: "OTEL_METRICS_EXPORTER", value: "none"},
		{name: "OTEL_LOGS_EXPORTER", value: "none"},
	]
}

"points every container's OTel SDK at the Alloy on its node, over gRPC": test.#TraitRender & _otlp & {
	parameter: {}
	expect: output: spec: template: spec: containers: [
		{name: "shop", env: (_env & {}).out @exact()},
		{name: "proxy", env: (_env & {}).out @exact()},
	] @exact()
}

"over HTTP, on 4318": test.#TraitRender & _otlp & {
	parameter: protocol: "http/protobuf"
	expect: output: spec: template: spec: containers: [{env: (_env & {_endpoint: "http://alloy.alloy.svc:4318", _protocol: "http/protobuf"}).out}, _]
}

"only the containers named, under the service name given": test.#TraitRender & _otlp & {
	parameter: {containers: ["shop"], serviceName: "checkout"}
	expect: output: spec: template: spec: containers: [{name: "shop", env: (_env & {_service: "checkout"}).out}, {name: "proxy", env?: _|_}] @exact()
}

"an Alloy in another namespace": test.#TraitRender & _otlp & {
	parameter: alloyNamespace: "telemetry"
	expect: output: spec: template: spec: containers: [{env: [{value: "http://alloy.telemetry.svc:4317"}, ...]}, _]
}

"refuses a container the workload doesn't have": test.#TraitRender & _otlp & {
	parameter: containers: ["sidecar"]
	expect: error: =~"containers: shop has no container sidecar; it has shop, proxy"
}

"says where traces go": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "shop", namespace: "team-web"}
	parameter: image: "shop:1.0"
	traits: [{definition: "../crates/alloy/v1alpha1/definitions/otlp", parameter: {}}]
	expect: traits: "alloy-v1alpha1-otlp": {
		healthy: true
		message: "Sends traces over OTLP (grpc) to the Alloy on each pod's node, as service shop"
		details: {endpoint: "http://alloy.alloy.svc:4317", service: "shop"}
	}
}
