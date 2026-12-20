import "vela/test"

// No earlier version of the addon exists, so no migrations: a guard ahead of the deploy and a check after it, both on
// every install.
_m: addon: ".."

"ships the two checks and nothing that changes the cluster": test.#AddonRender & _m & {
	expect: {
		components: "dragonfly-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "dragonfly-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "dragonfly"}
			data: {
				"existing-install": =~"phase: guard"
				"peers-ready":      =~"phase: verify"
			} @exact()
		}]
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard may only list DaemonSets, StatefulSets and Deployments": test.#AddonRender & _m & {
	expect: components: "dragonfly-guard-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "dragonfly-guard"
		rules: [{apiGroups: ["apps"], resources: ["daemonsets", "statefulsets", "deployments"], verbs: ["list"]}] @exact()
	}] @contains()
}

"the check gets the client, the scheduler, the seed peers and the manager by name, and lists pods": test.#AddonRender & _m & {
	expect: components: "dragonfly-verify-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "dragonfly-verify"
		rules: [
			{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: ["dragonfly-client"], verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["statefulsets"], resourceNames: ["dragonfly-scheduler", "dragonfly-seed-client"], verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["dragonfly-manager"], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		] @exact()
	}] @contains()
}

"no manager to read in p2p mode": test.#AddonRender & _m & {
	parameter: mode: "p2p"
	expect: components: "dragonfly-verify-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{resources: ["deployments"]}] @contains() @not()
	}] @contains()
}

"the guard knows the release it may take over": test.#AddonRender & _m & {
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		properties: cmd: ["/migrate", "-addon", "dragonfly", "-phase", "guard", "-context", =~#""release":"dragonfly".*"releaseNamespace":"dragonfly-system"|"releaseNamespace":"dragonfly-system".*"release":"dragonfly""#] @exact()
	}] @contains()
}

"the check knows the mode": test.#AddonRender & _m & {
	parameter: mode: "p2p"
	expect: application: spec: components: [{
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "dragonfly", "-phase", "verify", "-context", =~#""managed":false"#] @exact()
	}] @contains()
}

"no checks with chartInstall false": test.#AddonRender & _m & {
	parameter: chartInstall: false
	expect: application: spec: components: [{name: =~"^(guard|verify)-"}] @contains() @not()
}
