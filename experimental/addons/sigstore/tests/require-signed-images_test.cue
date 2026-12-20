import "vela/test"

_policy: {
	definition: "../definitions/sigstore-require-signed-images"
	context: namespace: "payments"
	parameter: policy:  *"platform-signed" | string
}

_trait: {type: "sigstore/v1alpha1/signed-images", properties: {policy: "platform-signed"} @exact()}

"gives every component of a type with pods the signed-images trait, after its own": test.#ApplicationPolicyRender & _policy & {
	spec: components: [
		{name: "api", type: "webservice", properties: image: "ghcr.io/acme/api:1.4.0", traits: [{type: "scaler", properties: replicas: 2}]},
		{name: "migrate", type: "task", properties: image: "ghcr.io/acme/migrate:1.4.0"},
		{name: "config", type: "k8s-objects", properties: objects: []},
	]
	expect: output: {
		components: [
			{name: "api", type: "webservice", traits: [{type: "scaler"}, _trait] @exact()},
			{name: "migrate", traits: [_trait] @exact()},
			{name: "config", type: "k8s-objects", traits?: _|_},
		] @exact()
	}
}

"a component that already has the trait keeps its own": test.#ApplicationPolicyRender & _policy & {
	spec: components: [{name: "api", type: "webservice", properties: image: "a", traits: [{type: "sigstore/v1alpha1/signed-images", properties: policy: "team-signed"}]}]
	expect: output: components: [{traits: [{properties: policy: "team-signed"}] @exact()}]
}

"componentTypes names which types have pods": test.#ApplicationPolicyRender & _policy & {
	parameter: componentTypes: ["acme-service"]
	spec: components: [{name: "api", type: "acme-service", properties: {}}, {name: "web", type: "webservice", properties: image: "a"}]
	expect: output: components: [{name: "api", traits: [_trait]}, {name: "web", traits?: _|_}]
}

"refuses a policy name that isn't one": test.#ApplicationPolicyRender & _policy & {
	parameter: policy: "Platform Signed"
	spec: components: [{name: "api", type: "webservice", properties: image: "a"}]
	expect: error: =~"policy"
}
