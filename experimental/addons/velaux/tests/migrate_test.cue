import "vela/test"

_a: addon: ".."

// The 1.x addon's objects have the chart's names, so no version has a migration: a guard ahead of the deploy and a
// check after it, on every install.

"ships the two checks and nothing that changes the cluster": test.#AddonRender & _a & {
	expect: {
		components: "velaux-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "velaux-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "velaux"}
			data: {
				"existing-install": =~"phase: guard"
				"server-ready":     =~"phase: verify"
			} @exact()
		}]
		components: "velaux-migrate-access"?: _|_
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard may get the server's Deployment by name, and nothing else": test.#AddonRender & _a & {
	expect: components: "velaux-guard-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["velaux-server"], verbs: ["get"]}] @exact()
	}] @contains()
}

"the check may get the server's Deployment by name and list pods, and read no Secret": test.#AddonRender & _a & {
	expect: components: "velaux-verify-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["velaux-server"], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		] @exact()
	}] @contains()
}

"both checks run from the addon-migrate image, the guard told which release is the addon's": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		properties: cmd: ["/migrate", "-addon", "velaux", "-phase", "guard", "-context", #"{"namespace":"vela-system","installWith":"vela","release":"velaux"}"#] @exact()
	}, {
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "velaux", "-phase", "verify", "-context", #"{"namespace":"vela-system","installWith":"vela"}"#] @exact()
	}] @contains()
}

"releaseName tells the guard which Helm release it takes over": test.#AddonRender & _a & {
	parameter: releaseName: "velaux-hand"
	expect: application: spec: components: [{name: =~"^guard-", properties: cmd: [_, _, _, _, _, _, #"{"namespace":"vela-system","installWith":"vela","release":"velaux-hand"}"#]}] @contains()
}

"migration.enabled runs nothing, as there is nothing to migrate": test.#AddonRender & _a & {
	parameter: migration: enabled: true
	expect: application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
}

"a migration of your own deploys the admin Job, the adopt Job and the chart between its phases": test.#AddonRender & _a & {
	parameter: migration: attach: ["mine"]
	expect: application: spec: policies: [{name: "velaux-install", type: "override", properties: selector: ["velaux-admin-access", =~"^velaux-admin-", "velaux-adopt-access", =~"^velaux-adopt-", "velaux", _] @exact()}] @contains()
}
