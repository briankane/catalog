import "vela/test"

_withLocation: {
	definition: "fixtures/deployment"
	context: {name: "org-data", namespace: "platform"}
	parameter: image: "nginx:1.27"
}

_targets: [
	"https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-group.yaml",
	"https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-user.yaml",
]

"renders nothing: the connector makes the Location": test.#ComponentRender & _withLocation & {
	traits: [{definition: "../definitions/backstage-location", parameter: targets: _targets}]
	expect: outputs: {} @exact()
}

"says how many files Backstage reads from here": test.#ComponentStatus & _withLocation & {
	traits: [{definition: "../definitions/backstage-location", parameter: targets: _targets}]
	expect: traits: "backstage-location": {
		healthy: true
		message: "Backstage reads 2 catalog files from here, by url"
		details: {type: "url", targets: "2"} @exact()
	}
}

"one file": test.#ComponentStatus & _withLocation & {
	traits: [{definition: "../definitions/backstage-location", parameter: {type: "url", targets: [_targets[0]]}}]
	expect: traits: "backstage-location": message: "Backstage reads 1 catalog file from here, by url"
}

"refuses a location with no targets": test.#ComponentRender & _withLocation & {
	traits: [{definition: "../definitions/backstage-location", parameter: {}}]
	expect: error: =~"targets"
}

"keeps 1.2.0's example working, system and all": test.#ComponentRender & _withLocation & {
	traits: [{definition: "../definitions/backstage-location", parameter: {
		type:   "url"
		system: "vela-backstage-demo"
		targets: [
			"https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-group.yaml",
			"https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-user.yaml",
			"https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-domain.yaml",
			"https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-api.yaml",
		]
	}}]
	expect: output: kind: "Deployment"
}
