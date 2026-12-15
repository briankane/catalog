import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// cilium/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-cilium"
	spec: components: [{
		properties: {
			objects: [{
				kind: "ComponentDefinition"
				metadata: name: "cilium-v1alpha1-cluster-policy"
				spec: {crate: "cilium", apiVersion: "v1alpha1"}
			}, {
				kind: "TraitDefinition"
				metadata: name: "cilium-v1alpha1-network-policy"
				spec: {crate: "cilium", apiVersion: "v1alpha1"}
			}] @contains()
		}
	}]
}]

_check: {
	_clusters: *["local"] | [...string]
	_ns:       *"kube-system" | string
	out: {
		name: "cilium-check"
		type: "cilium-check"
		properties: {clusters: _clusters, namespace: _ns, minVersion: "1.18"} @exact()
	}
}

_crate: {name: "crate-cilium", type: "apply-component"}

"by default, checks the hub runs Cilium, then installs the definitions there, and nothing else": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "crate-cilium": _crateDefs
		application: spec: {
			components: [{name: "crate-cilium"}] @exact()
			policies?: _|_
			workflow: steps: [(_check & {}).out, _crate] @exact()
		}
		plan: dependencies?: _|_
	}
}

"clusters reach the check, and the definitions still install on the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "eu-1"]
	expect: application: spec: {
		components: [{name: "crate-cilium"}] @exact()
		policies?: _|_
		workflow: steps: [(_check & {_clusters: ["local", "eu-1"]}).out, _crate] @exact()
	}
}

"ciliumNamespace reaches the check": test.#AddonRender & {
	addon: ".."
	parameter: ciliumNamespace: "cilium"
	expect: application: spec: workflow: steps: [(_check & {_ns: "cilium"}).out, _crate] @exact()
}

"a namespace that isn't a namespace name is refused": test.#AddonRender & {
	addon: ".."
	parameter: ciliumNamespace: "Kube_System"
	expect: error: =~"Kube_System"
}

"an empty cluster name is refused": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", ""]
	expect: error: =~"clusters has an empty name: name each cluster as vela cluster list shows it"
}

"no clusters at all is refused": test.#AddonRender & {
	addon: ".."
	parameter: clusters: []
	expect: error: =~"clusters is empty: name at least one cluster to check, such as local"
}
