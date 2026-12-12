import "vela/test"

_mesh: {
	definition: "istio/v1alpha1/mesh"
	context: {name: "web", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web", spec: template: spec: containers: [{name: "web", image: "web"}]}
}

"by default enrols the pods in the ambient mesh": test.#TraitRender & _mesh & {
	parameter: {}
	expect: output: spec: template: metadata: {
		labels: {"istio.io/dataplane-mode": "ambient"} @exact()
		annotations?: _|_
	}
}

"sidecar mode asks for a sidecar from the default revision tag": test.#TraitRender & _mesh & {
	parameter: mode: "sidecar"
	expect: output: spec: template: metadata: {
		labels: {"sidecar.istio.io/inject": "true", "istio.io/rev": "default"} @exact()
		annotations?: _|_
	}
}

"sidecar mode on the canary revision": test.#TraitRender & _mesh & {
	parameter: {mode: "sidecar", revision: "canary"}
	expect: output: spec: template: metadata: {
		labels: {"sidecar.istio.io/inject": "true", "istio.io/rev": "canary"} @exact()
	}
}

"the sidecar's resources, excluded ports and start order as Istio's annotations": test.#TraitRender & _mesh & {
	parameter: {
		mode: "sidecar"
		proxyResources: {requests: {cpu: "50m", memory: "64Mi"}, limits: {cpu: 1, memory: "256Mi"}}
		excludeInboundPorts: [8081, 9090]
		excludeOutboundPorts: [5432]
		holdApplicationUntilProxyStarts: true
	}
	expect: output: spec: template: metadata: {
		annotations: {
			"sidecar.istio.io/proxyCPU":                     "50m"
			"sidecar.istio.io/proxyMemory":                  "64Mi"
			"sidecar.istio.io/proxyCPULimit":                "1"
			"sidecar.istio.io/proxyMemoryLimit":             "256Mi"
			"traffic.sidecar.istio.io/excludeInboundPorts":  "8081,9090"
			"traffic.sidecar.istio.io/excludeOutboundPorts": "5432"
			"proxy.istio.io/config":                         #"{"holdApplicationUntilProxyStarts":true}"#
		} @exact()
	}
}

"mode none keeps the pods out of the mesh, whatever their namespace says": test.#TraitRender & _mesh & {
	parameter: mode: "none"
	expect: output: spec: template: metadata: {
		labels: {"istio.io/dataplane-mode": "none", "sidecar.istio.io/inject": "false"} @exact()
	}
}

"a waypoint labels the pods and the component's Service to use it": test.#ComponentRender & {
	definition: "fixtures/webservice"
	context: {name: "web", namespace: "shop"}
	parameter: {image: "web:1.0", port: 8080}
	traits: [{definition: "istio/v1alpha1/mesh", parameter: waypoint: "shop-waypoint"}]
	expect: {
		output: spec: template: metadata: {
			labels: {"app.oam.dev/component": "web", "istio.io/dataplane-mode": "ambient", "istio.io/use-waypoint": "shop-waypoint"} @exact()
		}
		outputs: webserviceExpose: metadata: labels: {"istio.io/use-waypoint": "shop-waypoint"}
	}
}

"a waypoint on a component with no Service labels the pods alone": test.#ComponentRender & {
	definition: "fixtures/webservice"
	context: {name: "worker", namespace: "shop"}
	parameter: image: "worker:1.0"
	traits: [{definition: "istio/v1alpha1/mesh", parameter: waypoint: "shop-waypoint"}]
	expect: {
		output: spec: template: metadata: labels: "istio.io/use-waypoint": "shop-waypoint"
		outputs: webserviceExpose?: _|_
	}
}

"a waypoint outside ambient mode is refused": test.#TraitRender & _mesh & {
	parameter: {mode: "sidecar", waypoint: "shop-waypoint"}
	expect: error: =~"waypoint needs mode ambient: sidecars take their HTTP rules themselves"
}

"a sidecar setting outside sidecar mode is refused": test.#TraitRender & _mesh & {
	parameter: excludeInboundPorts: [8081]
	expect: error: =~"excludeInboundPorts applies to sidecars: set mode sidecar"
}

"the canary revision outside sidecar mode is refused": test.#TraitRender & _mesh & {
	parameter: revision: "canary"
	expect: error:       =~"revision picks the control plane a sidecar comes from: set mode sidecar. Ambient pods follow ztunnel, and a waypoint takes its revision on the waypoint component"
}

"a StatefulSet's pods are enrolled the same way": test.#TraitRender & {
	definition: "istio/v1alpha1/mesh"
	context: {name: "db", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "db", spec: template: spec: containers: [{name: "db", image: "db"}]}
	parameter: {}
	expect: output: spec: template: metadata: labels: "istio.io/dataplane-mode": "ambient"
}

"says the pods are in the ambient mesh": test.#ComponentStatus & {
	definition: "fixtures/webservice"
	context: {name: "web", namespace: "shop"}
	parameter: image: "web:1.0"
	traits: [{definition: "istio/v1alpha1/mesh", parameter: {}}]
	expect: traits: "istio-v1alpha1-mesh": {healthy: true, message: "In the ambient mesh", details: {mode: "ambient"}}
}

"says which waypoint": test.#ComponentStatus & {
	definition: "fixtures/webservice"
	context: {name: "web", namespace: "shop"}
	parameter: image: "web:1.0"
	traits: [{definition: "istio/v1alpha1/mesh", parameter: waypoint: "shop-waypoint"}]
	expect: traits: "istio-v1alpha1-mesh": {healthy: true, message: "In the ambient mesh, through waypoint shop-waypoint"}
}

"says the sidecar's revision": test.#ComponentStatus & {
	definition: "fixtures/webservice"
	context: {name: "web", namespace: "shop"}
	parameter: image: "web:1.0"
	traits: [{definition: "istio/v1alpha1/mesh", parameter: {mode: "sidecar", revision: "canary"}}]
	expect: traits: "istio-v1alpha1-mesh": {healthy: true, message: "Sidecar from revision tag canary", details: {mode: "sidecar", revision: "canary"}}
}

"says it is out of the mesh": test.#ComponentStatus & {
	definition: "fixtures/webservice"
	context: {name: "web", namespace: "shop"}
	parameter: image: "web:1.0"
	traits: [{definition: "istio/v1alpha1/mesh", parameter: mode: "none"}]
	expect: traits: "istio-v1alpha1-mesh": {healthy: true, message: "Out of the mesh"}
}

"holding the application for its sidecar outside sidecar mode is refused": test.#TraitRender & _mesh & {
	parameter: holdApplicationUntilProxyStarts: true
	expect: error: =~"holdApplicationUntilProxyStarts applies to sidecars: set mode sidecar"
}
