import "vela/test"

_mesh: {
	definition: "linkerd/v1alpha1/mesh"
	context: {name: "web", namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web", spec: template: spec: containers: [{name: "web", image: "web"}]}
}

"by default injects a proxy into the pods": test.#TraitRender & _mesh & {
	parameter: {}
	expect: output: spec: template: metadata: {
		annotations: {"linkerd.io/inject": "enabled"} @exact()
		labels?: _|_
	}
}

"ingress mode, for a gateway's own pods": test.#TraitRender & _mesh & {
	parameter: inject: "ingress"
	expect: output: spec: template: metadata: annotations: {"linkerd.io/inject": "ingress"} @exact()
}

"disabled keeps the pods out of the mesh, whatever their namespace says": test.#TraitRender & _mesh & {
	parameter: inject: "disabled"
	expect: output: spec: template: metadata: annotations: {"linkerd.io/inject": "disabled"} @exact()
}

"the proxy's resources, ports, inbound policy and log level as Linkerd's annotations": test.#TraitRender & _mesh & {
	parameter: {
		proxyResources: {requests: {cpu: "50m", memory: "32Mi"}, limits: {cpu: 1, memory: "128Mi"}}
		opaquePorts: [5432, 6379]
		skipInboundPorts: [9090]
		skipOutboundPorts: [3306]
		defaultInboundPolicy: "all-authenticated"
		logLevel: "warn,linkerd=debug"
	}
	expect: output: spec: template: metadata: annotations: {
		"linkerd.io/inject":                         "enabled"
		"config.linkerd.io/proxy-cpu-request":       "50m"
		"config.linkerd.io/proxy-memory-request":    "32Mi"
		"config.linkerd.io/proxy-cpu-limit":         "1"
		"config.linkerd.io/proxy-memory-limit":      "128Mi"
		"config.linkerd.io/opaque-ports":            "5432,6379"
		"config.linkerd.io/skip-inbound-ports":      "9090"
		"config.linkerd.io/skip-outbound-ports":     "3306"
		"config.linkerd.io/default-inbound-policy":  "all-authenticated"
		"config.linkerd.io/proxy-log-level":         "warn,linkerd=debug"
	} @exact()
}

"a CronJob's pods are under its job template": test.#TraitRender & {
	definition: "linkerd/v1alpha1/mesh"
	context: {name: "report", namespace: "shop"}
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "report", spec: {schedule: "0 * * * *", jobTemplate: spec: template: spec: containers: [{name: "report", image: "report"}]}}
	parameter: {}
	expect: output: spec: {
		jobTemplate: spec: template: metadata: annotations: {"linkerd.io/inject": "enabled"} @exact()
		template?: _|_
	}
}

"proxy settings on pods kept out of the mesh are refused": test.#TraitRender & _mesh & {
	parameter: {inject: "disabled", opaquePorts: [5432]}
	expect: error: =~"opaquePorts applies to an injected proxy: set inject to enabled or ingress"
}

"proxy resources on pods kept out of the mesh are refused": test.#TraitRender & _mesh & {
	parameter: {inject: "disabled", proxyResources: requests: cpu: "10m"}
	expect: error: =~"proxyResources applies to an injected proxy: set inject to enabled or ingress"
}

_meshStatus: {
	definition: "fixtures/deployment"
	context: {name: "web", namespace: "shop"}
	parameter: image: "web:1.0"
	_trait: {...}
	traits: [{definition: "linkerd/v1alpha1/mesh", parameter: _trait}]
}

"says the pods are in the mesh": test.#ComponentStatus & _meshStatus & {
	_trait: {}
	expect: traits: "linkerd-v1alpha1-mesh": {healthy: true, message: "In the mesh: each pod gets a Linkerd proxy on its next start", details: inject: "enabled"}
}

"says ingress mode": test.#ComponentStatus & _meshStatus & {
	_trait: inject: "ingress"
	expect: traits: "linkerd-v1alpha1-mesh": {healthy: true, message: "In the mesh in ingress mode: each pod gets a Linkerd proxy that routes by request", details: inject: "ingress"}
}

"says out of the mesh": test.#ComponentStatus & _meshStatus & {
	_trait: inject: "disabled"
	expect: traits: "linkerd-v1alpha1-mesh": {healthy: true, message: "Out of the mesh: no proxy is injected", details: inject: "disabled"}
}
