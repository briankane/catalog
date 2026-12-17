import "vela/test"

// 0.3.1's parameters, carried forward by vela addon upgrade, each still accepted.

"0.3.1's default image, gone from Docker Hub, means the chart's own": test.#AddonRender & {
	addon: ".."
	parameter: image: "bitnami/kube-state-metrics:2.4.2"
	expect: components: "kube-state-metrics": properties: values: image: {pullPolicy: "IfNotPresent"} @exact()
}

"0.3.1's image on a mirror moves the registry and the repository, and its tag is dropped": test.#AddonRender & {
	addon: ".."
	parameter: image: "mirror.example.com:5000/kube-state-metrics/kube-state-metrics:v2.10.0"
	expect: components: "kube-state-metrics": properties: values: image: {
		registry:   "mirror.example.com:5000"
		repository: "kube-state-metrics/kube-state-metrics"
		tag?:       _|_
	}
}

"Bitnami's legacy copy of 0.3.1's image means the chart's own too: its tags aren't the chart's": test.#AddonRender & {
	addon: ".."
	parameter: image: "bitnamilegacy/kube-state-metrics:2.4.2"
	expect: components: "kube-state-metrics": properties: values: image: {pullPolicy: "IfNotPresent"} @exact()
}

"a mirror of Bitnami's image means the chart's own as well": test.#AddonRender & {
	addon: ".."
	parameter: image: "mirror.example.com/bitnami/kube-state-metrics:2.4.2"
	expect: components: "kube-state-metrics": properties: values: image: {pullPolicy: "IfNotPresent"} @exact()
}

"0.3.1's image on Docker Hub reads as docker.io": test.#AddonRender & {
	addon: ".."
	parameter: image: "someone/kube-state-metrics:v2.21.0"
	expect: components: "kube-state-metrics": properties: values: image: {registry: "docker.io", repository: "someone/kube-state-metrics"}
}

"imageRegistry wins over 0.3.1's image registry, keeping its repository": test.#AddonRender & {
	addon: ".."
	parameter: {image: "mirror.example.com/kube-state-metrics/kube-state-metrics", imageRegistry: "registry.example.com"}
	expect: components: "kube-state-metrics": properties: values: image: {registry: "registry.example.com", repository: "kube-state-metrics/kube-state-metrics"}
}

"0.3.1's imagePullPolicy keeps its meaning": test.#AddonRender & {
	addon: ".."
	parameter: imagePullPolicy: "Never"
	expect: components: "kube-state-metrics": properties: values: image: pullPolicy: "Never"
}

"0.3.1's cpu and memory set the request and the limit, as its resource trait did": test.#AddonRender & {
	addon: ".."
	parameter: {cpu: 0.1, memory: "250Mi"}
	expect: components: "kube-state-metrics": properties: values: resources: {
		requests: {cpu: 0.1, memory: "250Mi"} @exact()
		limits: {cpu: 0.1, memory: "250Mi"} @exact()
	} @exact()
}

"0.3.1's memory alone leaves CPU unset": test.#AddonRender & {
	addon: ".."
	parameter: memory: "128Mi"
	expect: components: "kube-state-metrics": properties: values: resources: {requests: {memory: "128Mi"} @exact(), limits: {memory: "128Mi"} @exact()} @exact()
}

"0.3.1's cpu beside resources is refused, saying which to keep": test.#AddonRender & {
	addon: ".."
	parameter: {cpu: 0.1, resources: requests: cpu: "20m"}
	expect: error: =~"cpu and memory are 0.3.x's, and resources replaces them"
}

"0.3.1's namespace and clusters keep their meaning": test.#AddonRender & {
	addon: ".."
	parameter: {namespace: "monitoring", clusters: ["spoke-eu"]}
	expect: {
		components: "kube-state-metrics": properties: release: namespace: "monitoring"
		application: spec: policies: [{name: "deploy-kube-state-metrics", properties: {clusters: ["spoke-eu"]} @exact()}] @contains()
	}
}

// The move from 0.3.1, with every parameter 0.3.1's VelaUX form stores.
_from031: {
	addon:           ".."
	previousVersion: "0.3.1"
	parameter: {namespace: "o11y-system", image: "bitnami/kube-state-metrics:2.4.2", imagePullPolicy: "IfNotPresent", cpu: 0.1, memory: "250Mi"}
}

"an upgrade from 0.3.1 clears 0.3.1's kube-state-metrics around the chart, without being asked": _from031 & test.#AddonRender & {
	expect: {
		components: "kube-state-metrics": type: "helmchart"
		application: spec: workflow: steps: [
			{name: "migrate-record", type: "kube-state-metrics-install-check", properties: check: "record"},
			{name: "migrate-pre", properties: policies: ["deploy-kube-state-metrics", "kube-state-metrics-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-kube-state-metrics", "kube-state-metrics-install"]},
			{name: "migrate-post", properties: policies: ["deploy-kube-state-metrics", "kube-state-metrics-migrate-post"]},
		] @exact()
		application: spec: components: [{name: =~"^kube-state-metrics-migrate-pre-", properties: cmd: [=~#""enabled":true"#] @contains()}] @contains()
		application: spec: components: [{name: =~"^kube-state-metrics-migrate-pre-", properties: cmd: [=~#""clear-0x":true"#] @contains()}] @contains()
	}
}

"clearing 0.3.1's kube-state-metrics can be switched off": _from031 & test.#AddonRender & {
	parameter: migration: "clear-0x": false
	expect: application: spec: components: [{name: =~"^kube-state-metrics-migrate-pre-", properties: cmd: [=~#""clear-0x":false"#] @contains()}] @contains()
}

"0.3.1's namespace is orphaned, never deleted, whichever version runs": _from031 & test.#AddonRender & {
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "kube-state-metrics-keep-0x"
		properties: rules: [{selector: componentNames: ["addon-kube-state-metrics-ns"], propagation: "orphan"}] @exact()
	}] @contains()
}

"an upgrade within 1.x runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "9.0.0"
	expect: {
		components: "kube-state-metrics-migrations"?: _|_
		components: "kube-state-metrics": properties: chart: version: "9.2.0"
		application: spec: workflow: steps: [{name: "deploy-deploy-kube-state-metrics"}] @exact()
	}
}

"an upgrade within 1.x to the next chart major is refused": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "9.2.0"
	parameter: version: "10.0.0"
	expect: error: =~"version 10.0.0 is major 10"
}
