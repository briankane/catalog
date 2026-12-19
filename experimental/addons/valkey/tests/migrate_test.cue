import "vela/test"

_a: addon: ".."

// The first version of the addon, so no migrations: guards ahead of the deploy and a check after it, on every install.

"ships the three checks and nothing that changes the cluster": test.#AddonRender & _a & {
	expect: {
		components: "valkey-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "valkey-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "valkey"}
			data: {
				"existing-install": =~"phase: guard"
				"namespaces-exist": =~"phase: guard"
				"operator-ready":   =~"phase: verify"
			} @exact()
		}]
		components: "valkey-migrate-access"?: _|_
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard may list Deployments only, for an operator under any name, with valkey alone": test.#AddonRender & _a & {
	expect: components: "valkey-guard-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}] @exact()
	}] @contains()
}

"the check may get the six CRDs and the operator by name, and list pods": test.#AddonRender & _a & {
	expect: components: "valkey-verify-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: [
				"valkeybackups.hyperspike.io", "valkeyglobals.hyperspike.io", "valkeys.hyperspike.io",
				"valkeyscheduledbackups.hyperspike.io", "valkeystreamgroups.hyperspike.io", "valkeyusers.hyperspike.io",
			] @exact(), verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["valkey-operator-controller-manager"], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		] @exact()
	}] @contains()
}

"both checks run from the addon-migrate image, with what each needs to know": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		properties: cmd: ["/migrate", "-addon", "valkey", "-phase", "guard", "-context", #"{"namespace":"valkey-system","installWith":"vela","namespaces":[],"release":"valkey"}"#] @exact()
	}, {
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "valkey", "-phase", "verify", "-context", =~#"^\{"crds":\["valkeybackups.hyperspike.io",.*\],"deployment":"valkey-operator-controller-manager","namespace":"valkey-system","installWith":"vela"\}$"#] @exact()
	}] @contains()
}

"migration.enabled runs nothing, as there is nothing to migrate": test.#AddonRender & _a & {
	parameter: migration: enabled: true
	expect: application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
}

"a migration of your own deploys the namespace, the chart and the in-use marker between its phases": test.#AddonRender & _a & {
	parameter: migration: attach: ["mine"]
	expect: application: spec: {
		policies: [{name: "valkey-install", type: "override", properties: selector: ["valkey-namespace", "valkey", "valkey-crds-access", =~"^valkey-crds-", "valkey-in-use-guard", "valkey-in-use", _] @exact()}] @contains()
	}
}

"releaseName tells the guard which release it takes over": test.#AddonRender & _a & {
	parameter: releaseName: "valkey-operator"
	expect: application: spec: components: [{name: =~"^guard-", properties: cmd: [_, _, _, _, _, _, #"{"namespace":"valkey-system","installWith":"vela","namespaces":[],"release":"valkey-operator"}"#]}] @contains()
}
