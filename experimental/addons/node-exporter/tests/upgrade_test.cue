import "vela/test"

// 0.3.0's parameters, carried forward by vela addon upgrade, each still accepted.

"0.3.0's default image means the chart's own": test.#AddonRender & {
	addon: ".."
	parameter: image: "quay.io/prometheus/node-exporter"
	expect: components: "node-exporter": properties: values: image: {distroless: true, pullPolicy: "IfNotPresent"} @exact()
}

"0.3.0's image on a mirror moves the registry and the repository, and its tag is dropped": test.#AddonRender & {
	addon: ".."
	parameter: image: "mirror.example.com:5000/prom/node-exporter:v1.3.1"
	expect: components: "node-exporter": properties: values: image: {
		registry:   "mirror.example.com:5000"
		repository: "prom/node-exporter"
		tag?:       _|_
	}
}

"0.3.0's image on Docker Hub reads as docker.io": test.#AddonRender & {
	addon: ".."
	parameter: image: "prom/node-exporter"
	expect: components: "node-exporter": properties: values: image: {registry: "docker.io", repository: "prom/node-exporter"}
}

"imageRegistry wins over 0.3.0's image registry, keeping its repository": test.#AddonRender & {
	addon: ".."
	parameter: {image: "mirror.example.com/prom/node-exporter", imageRegistry: "registry.example.com"}
	expect: components: "node-exporter": properties: values: image: {registry: "registry.example.com", repository: "prom/node-exporter"}
}

"0.3.0's imagePullPolicy keeps its meaning": test.#AddonRender & {
	addon: ".."
	parameter: imagePullPolicy: "Never"
	expect: components: "node-exporter": properties: values: image: pullPolicy: "Never"
}

"0.3.0's cpu and memory set the request and the limit, as its resource trait did": test.#AddonRender & {
	addon: ".."
	parameter: {cpu: 0.1, memory: "250Mi"}
	expect: components: "node-exporter": properties: values: resources: {
		requests: {cpu: 0.1, memory: "250Mi"} @exact()
		limits: {cpu: 0.1, memory: "250Mi"} @exact()
	} @exact()
}

"0.3.0's memory alone leaves CPU unset": test.#AddonRender & {
	addon: ".."
	parameter: memory: "128Mi"
	expect: components: "node-exporter": properties: values: resources: {requests: {memory: "128Mi"} @exact(), limits: {memory: "128Mi"} @exact()} @exact()
}

"0.3.0's cpu beside resources is refused, saying which to keep": test.#AddonRender & {
	addon: ".."
	parameter: {cpu: 0.1, resources: requests: cpu: "20m"}
	expect: error: =~"cpu and memory are 0.3.0's, and resources replaces them"
}

"0.3.0's namespace and clusters keep their meaning": test.#AddonRender & {
	addon: ".."
	parameter: {namespace: "monitoring", clusters: ["spoke-eu"]}
	expect: {
		components: "node-exporter": properties: release: namespace: "monitoring"
		application: spec: policies: [{name: "deploy-node-exporter", properties: {clusters: ["spoke-eu"]} @exact()}] @contains()
	}
}

// The move from 0.3.0, with every parameter 0.3.0's VelaUX form stores.
_from030: {
	addon:           ".."
	previousVersion: "0.3.0"
	parameter: {namespace: "o11y-system", image: "quay.io/prometheus/node-exporter", imagePullPolicy: "IfNotPresent", cpu: 0.1, memory: "250Mi"}
}

"an upgrade from 0.3.0 checks the port, then clears 0.3.0's exporter around the chart, without being asked": _from030 & test.#AddonRender & {
	expect: {
		components: "node-exporter": type: "helmchart"
		application: spec: workflow: steps: [
			{name: "guard", properties: policies: ["deploy-node-exporter", "node-exporter-guard"]},
			{name: "guard-clean-up", properties: check: "remove"},
			{name: "migrate-record", type: "node-exporter-install-check", properties: check: "record"},
			{name: "migrate-pre", properties: policies: ["deploy-node-exporter", "node-exporter-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-node-exporter", "node-exporter-install"]},
			{name: "migrate-post", properties: policies: ["deploy-node-exporter", "node-exporter-migrate-post"]},
		] @exact()
		application: spec: components: [{name: =~"^migrate-pre-", properties: cmd: [=~#""enabled":true"#] @contains()}] @contains()
		application: spec: components: [{name: =~"^migrate-pre-", properties: cmd: [=~#""clear-0x":true"#] @contains()}] @contains()
	}
}

"clearing 0.3.0's exporter can be switched off": _from030 & test.#AddonRender & {
	parameter: migration: "clear-0x": false
	expect: application: spec: components: [{name: =~"^migrate-pre-", properties: cmd: [=~#""clear-0x":false"#] @contains()}] @contains()
}

"0.3.0's namespace is orphaned, never deleted, whichever version runs": _from030 & test.#AddonRender & {
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "node-exporter-keep-0x"
		properties: rules: [{selector: componentNames: ["addon-node-exporter-ns"], propagation: "orphan"}] @exact()
	}] @contains()
}

"an upgrade within 1.x runs no migrations and checks the port as a fresh install does": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "6.0.0"
	expect: {
		components: "node-exporter-migrate-access"?: _|_
		components: "node-exporter": properties: chart: version: "6.0.1"
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}] @exact()
	}
}

"an upgrade within 1.x to the next chart major is refused": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "6.0.1"
	parameter: version: "7.0.0"
	expect: error: =~"version 7.0.0 is major 7"
}
