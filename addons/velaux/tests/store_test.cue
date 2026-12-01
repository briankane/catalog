import "vela/test"

"keeps its datastore namespace, with VelaUX's records, when disabled": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			type: "garbage-collect"
			properties: {
				rules: [{selector: componentNames: ["velaux-store-namespace"], strategy: "never"}] @contains()
			}
		}] @contains()
	}
}
