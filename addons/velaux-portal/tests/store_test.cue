import "vela/test"

"keeps its datastore namespace, with the portal's records and keys, when disabled": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			type: "garbage-collect"
			properties: {
				rules: [{selector: componentNames: ["velaux-portal-store-namespace"], strategy: "never"}] @contains()
			}
		}] @contains()
	}
}
