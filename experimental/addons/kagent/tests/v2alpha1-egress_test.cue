import "vela/test"

_e2: {
	definition: "../crates/kagent/v2alpha1/definitions/egress"
	context: {name: "sre", namespace: "team-a"}
}

_sre: {
	apiVersion: "api.kagent.dev/v1alpha3"
	kind:       "Agent"
	metadata: name: "sre"
	spec: {harnessRef: name: "runtime", template: inline: {modelConfig: name: "haiku", systemPrompt: "hi"}}
}

_onSre: {
	definition: "../crates/kagent/v2alpha1/definitions/agent"
	context: {name: "sre", namespace: "team-a"}
	parameter: {harness: "runtime", template: inline: {model: name: "haiku", systemPrompt: "hi"}}
}

_github: destinations: [{origin: "https://api.github.com", credential: {header: "Authorization", prefix: "Bearer ", secret: {name: "github", key: "token"}}}]

"an EgressPolicy named for the component, the credential a Secret reference": test.#TraitRender & _e2 & {
	workload:  _sre
	parameter: _github
	expect: {
		output: spec: egressPolicyRefs: [{name: "sre-egress"}]
		outputs: policy: {
			apiVersion: "api.kagent.dev/v1alpha3"
			kind:       "EgressPolicy"
			metadata: name: "sre-egress"
			spec: destinations: [{
				origin: "https://api.github.com"
				authentication: {header: "Authorization", prefix: "Bearer ", secretKeyRef: {name: "github", key: "token"}, actorJwt?: _|_}
			}]
		}
	}
}

"an origin with no credential, and one with an actor token": test.#TraitRender & _e2 & {
	workload: _sre
	parameter: destinations: [{origin: "https://pypi.org"}, {origin: "https://api.example.com", actorJwt: audiences: ["api.example.com"]}]
	expect: outputs: policy: spec: destinations: [
		{origin: "https://pypi.org", authentication?: _|_},
		{origin: "https://api.example.com", authentication: actorJwt: audiences: ["api.example.com"]},
	]
}

"refuses a credential and an actor token on one origin": test.#TraitRender & _e2 & {
	workload: _sre
	parameter: destinations: [{origin: "https://api.github.com", credential: {header: "Authorization", secret: {name: "github", key: "token"}}, actorJwt: audiences: ["x"]}]
	expect: error: =~"destination https://api.github.com takes credential or actorJwt: choose one"
}

"refuses a second egress policy on one component": test.#TraitRender & _e2 & {
	workload: _sre & {spec: egressPolicyRefs: [{name: "shared-egress"}]}
	parameter: _github
	expect: error: =~"this component names EgressPolicy shared-egress already"
}

"refuses an origin with no scheme": test.#TraitRender & _e2 & {
	workload: _sre
	parameter: destinations: [{origin: "api.github.com"}]
	expect: error: =~"origin"
}

"the message counts origins and credentials": test.#ComponentStatus & _onSre & {
	traits: [{definition: "../crates/kagent/v2alpha1/definitions/egress", parameter: _github}]
	expect: traits: egress: {message: "Allows 1 origin, injects 1 credential", details: {policy: "sre-egress", origins: "https://api.github.com"}}
}

"no credential, no injection": test.#ComponentStatus & _onSre & {
	traits: [{definition: "../crates/kagent/v2alpha1/definitions/egress", parameter: destinations: [{origin: "https://pypi.org"}, {origin: "https://files.pythonhosted.org"}]}]
	expect: traits: egress: message: "Allows 2 origins"
}
