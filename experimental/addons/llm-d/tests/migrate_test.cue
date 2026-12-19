import "vela/test"

// No earlier version of the addon exists, so no migrations: a guard ahead of the deploy and a check after it, both on
// every install.

"ships the two checks and nothing that changes the cluster": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "llm-d-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "llm-d-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "llm-d"}
			data: {
				"existing-install": =~"phase: guard"
				"crds-ready":       =~"phase: verify"
			} @exact()
		}]
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard and the check may get the three CRDs, by name, and nothing else": test.#AddonRender & {
	addon: ".."
	_rules: [{
		apiGroups: ["apiextensions.k8s.io"]
		resources: ["customresourcedefinitions"]
		resourceNames: ["inferencepools.inference.networking.k8s.io", "inferenceobjectives.llm-d.ai", "inferencemodelrewrites.llm-d.ai"]
		verbs: ["get"]
	}]
	expect: components: {
		"llm-d-guard-access": properties: objects: [{kind: "ClusterRole", metadata: name: "llm-d-guard", rules: _rules @exact()}] @contains()
		"llm-d-verify-access": properties: objects: [{kind: "ClusterRole", metadata: name: "llm-d-verify", rules: _rules @exact()}] @contains()
	}
}

"the guard is told whether the addon installs the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: crds: "existing"
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "llm-d", "-phase", "guard", "-context", =~#"^\{"mode":"existing","crds":\["inferencepools.inference.networking.k8s.io","inferenceobjectives.llm-d.ai","inferencemodelrewrites.llm-d.ai"\]"#]
	}] @contains()
}

"the check is given each CRD's version and, with crds=install, the release it must come from": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.0.0"
	expect: application: spec: components: [{
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "llm-d", "-phase", "verify", "-context", =~#""annotation":"inference.networking.k8s.io/bundle-version","value":"v1.6.2""# & =~#""annotation":"llm-d.ai/bundle-version","value":"v1.0.0""# & =~#""name":"inferencemodelrewrites.llm-d.ai","version":"v1alpha2""#]
	}] @contains()
}

"with crds=existing the check asks for no release": test.#AddonRender & {
	addon: ".."
	parameter: crds: "existing"
	expect: application: spec: components: [{
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "llm-d", "-phase", "verify", "-context", !~"bundle"]
	}] @contains()
}
