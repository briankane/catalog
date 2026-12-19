import "vela/test"

// No earlier version of the addon exists, so no migrations: one guard ahead of the deploy, on every install.

"ships the one guard and nothing that changes the cluster": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "snapshot-controller-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "snapshot-controller-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "snapshot-controller"}
			data: {"existing-controller": =~"phase: guard"} @exact()
		}]
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard may only list Deployments": test.#AddonRender & {
	addon: ".."
	expect: components: "snapshot-controller-guard-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "snapshot-controller-guard"
		rules: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}] @exact()
	}] @contains()
}

"the guard knows the addon's own controller by namespace and name": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "snapshots"
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		properties: cmd: ["/migrate", "-addon", "snapshot-controller", "-phase", "guard", "-context", =~#""controllerNamespace":"snapshots""# & =~#""controllerName":"snapshot-controller""#] @exact()
	}] @contains()
}
