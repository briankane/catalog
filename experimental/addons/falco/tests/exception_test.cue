import "vela/test"

_web: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "web"
	spec: template: spec: containers: [{name: "web", image: "nginx:1.27"}]
}

_exc: {
	definition: "falco/v1alpha1/exception"
	context: {name: "web", namespace: "shop", appName: "shop"}
	workload: _web
}

// What every exception matches on: the component's pods, by the labels KubeVela puts on them.
_fields: ["k8s.ns.name", "k8s.pod.label[app.oam.dev/name]", "k8s.pod.label[app.oam.dev/component]"]

"appends an exception for the component's pods to each named rule, in the Falco namespace": test.#TraitRender & _exc & {
	parameter: rules: ["Terminal shell in container", "Read sensitive file untrusted"]
	expect: {
		outputs: exception: {
			apiVersion: "artifact.falcosecurity.dev/v1alpha1"
			kind:       "Rulesfile"
			metadata: {name: "shop-shop-web-exception", namespace: "falco"}
			spec: {
				priority: 80
				inlineRules: [
					{required_engine_version: "0.62.0"},
					{required_plugin_versions: [{name: "container", version: "0.4.0"}]},
					{
						rule: "Terminal shell in container"
						exceptions: [{name: "vela_shop_shop_web", fields: _fields, values: [["shop", "shop", "web"]]}]
						override: exceptions: "append"
					},
					{
						rule: "Read sensitive file untrusted"
						exceptions: [{name: "vela_shop_shop_web", fields: _fields, values: [["shop", "shop", "web"]]}]
						override: exceptions: "append"
					},
				] @exact()
			} @exact()
		}
		// It patches nothing: the workload is as the component rendered it.
		output: _web
	}
}

"processes narrows it to those processes in the component's pods": test.#TraitRender & _exc & {
	parameter: {rules: ["Read sensitive file untrusted"], processes: ["vault-agent", "consul-template"]}
	expect: outputs: exception: spec: inlineRules: [_, _, {
		exceptions: [{
			name: "vela_shop_shop_web"
			fields: ["k8s.ns.name", "k8s.pod.label[app.oam.dev/name]", "k8s.pod.label[app.oam.dev/component]", "proc.name"]
			values: [["shop", "shop", "web", "vault-agent"], ["shop", "shop", "web", "consul-template"]]
		}]
	}]
}

"falcoNamespace for an addon in another namespace": test.#TraitRender & _exc & {
	parameter: {rules: ["Terminal shell in container"], falcoNamespace: "security"}
	expect: outputs: exception: metadata: namespace: "security"
}

"refuses no rules": test.#TraitRender & _exc & {
	parameter: rules: []
	expect: error: =~"rules"
}

_observed: {
	_conditions: [...{...}]
	outputs: exception: {
		metadata: {name: "shop-shop-web-exception", namespace: "falco", generation: 1}
		spec: {priority: 80, inlineRules: [{required_engine_version: "0.62.0"}, {required_plugin_versions: [{name: "container", version: "0.4.0"}]}, {rule: "Terminal shell in container"}, {rule: "Read sensitive file untrusted"}]}
		status: {observedGeneration: 1, conditions: _conditions}
	}
}

"healthy once installed, naming the rules it excepts": test.#TraitStatus & _exc & {
	parameter: rules: ["Terminal shell in container", "Read sensitive file untrusted"]
	observed: _observed & {_conditions: [{type: "Programmed", status: "True", reason: "Programmed", message: "ok"}]}
	expect: {
		healthy: true
		message: "Falco skips web's pods for Terminal shell in container, Read sensitive file untrusted, on every node it runs on"
		details: {rulesfile: "falco/shop-shop-web-exception", rules: "Terminal shell in container, Read sensitive file untrusted", reason: "Programmed"}
	}
}

"unhealthy with the operator's message": test.#TraitStatus & _exc & {
	parameter: rules: ["Terminal shell in container"]
	observed: _observed & {_conditions: [{type: "Programmed", status: "False", reason: "ProgramFailed", message: "InlineArtifactProgrammed is False (failing nodes: n1)"}]}
	expect: {
		healthy: false
		message: "InlineArtifactProgrammed is False (failing nodes: n1)"
	}
}

"waiting before the operator reports": test.#TraitStatus & _exc & {
	parameter: rules: ["Terminal shell in container"]
	observed: outputs: exception: metadata: generation: 1
	expect: {
		healthy: false
		message: "Waiting for the Falco Operator: check that the falco addon runs on this cluster, in namespace falco"
	}
}
