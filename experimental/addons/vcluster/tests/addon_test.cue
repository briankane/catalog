import "vela/test"

"installs the crate's one definition and nothing else": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "crate-vcluster": properties: objects: [{
			kind: "Application"
			metadata: name: "crate-vcluster"
			spec: components: [{
				properties: objects: [{
					kind: "ComponentDefinition"
					metadata: name: "vcluster-v1alpha1-vcluster"
					spec: {crate: "vcluster", apiVersion: "v1alpha1"}
				}]
			}]
		}]
		application: spec: {components: [{name: "crate-vcluster"}], policies?: _|_}
	}
}
