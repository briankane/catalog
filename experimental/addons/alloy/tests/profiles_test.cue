import "vela/test"

_profiles: {
	definition: "../crates/alloy/v1alpha1/definitions/profiles"
	context: {name: "shop", appName: "storefront", namespace: "team-web"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop", spec: template: spec: containers: [{name: "shop", image: "shop:1.0"}]}
}

"marks the pods for CPU and memory profiles, from the port given": test.#TraitRender & _profiles & {
	parameter: port: 6060
	expect: output: spec: template: metadata: annotations: {
		"profiles.grafana.com/cpu.scrape":    "true"
		"profiles.grafana.com/cpu.port":      "6060"
		"profiles.grafana.com/memory.scrape": "true"
		"profiles.grafana.com/memory.port":   "6060"
	} @exact()
}

"marks each type asked for": test.#TraitRender & _profiles & {
	parameter: {port: 8080, types: ["goroutine", "mutex"]}
	expect: output: spec: template: metadata: annotations: {
		"profiles.grafana.com/goroutine.scrape": "true"
		"profiles.grafana.com/goroutine.port":   "8080"
		"profiles.grafana.com/mutex.scrape":     "true"
		"profiles.grafana.com/mutex.port":       "8080"
	} @exact()
}

"refuses a type Alloy doesn't pull": test.#TraitRender & _profiles & {
	parameter: {port: 6060, types: ["heap"]}
	expect: error: =~"types"
}

"refuses no type": test.#TraitRender & _profiles & {
	parameter: {port: 6060, types: []}
	expect: error: =~"types names no profile type: name at least one, such as cpu"
}

"refuses a port out of range": test.#TraitRender & _profiles & {
	parameter: port: 70000
	expect: error: =~"port"
}

"says what it pulls, from where": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "shop", namespace: "team-web"}
	parameter: image: "shop:1.0"
	traits: [{definition: "../crates/alloy/v1alpha1/definitions/profiles", parameter: {port: 6060, types: ["cpu", "memory"]}}]
	expect: traits: "alloy-v1alpha1-profiles": {
		healthy: true
		message: "Profiles cpu, memory pulled from :6060 by the Alloy on each pod's node"
		details: {types: "cpu,memory", port: "6060"}
	}
}
