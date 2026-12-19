import "vela/test"

// No earlier version of the addon exists, so no migrations: a guard ahead of the deploy and a check after it, both on
// every install.
_m: {
	addon: ".."
	parameter: trustDomain: "hub.vela.test"
}

"ships the two checks and nothing that changes the cluster": test.#AddonRender & _m & {
	expect: {
		components: "spire-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "spire-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "spire"}
			data: {
				"existing-install": =~"phase: guard"
				"agents-ready":     =~"phase: verify"
			} @exact()
		}]
		application: spec: {
			components: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"the guard may only list StatefulSets and DaemonSets, and read SPIRE's CSI driver by name": test.#AddonRender & _m & {
	expect: components: "spire-guard-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "spire-guard"
			rules: [
				{apiGroups: ["apps"], resources: ["statefulsets", "daemonsets"], verbs: ["list"]},
				{apiGroups: ["storage.k8s.io"], resources: ["csidrivers"], resourceNames: ["csi.spiffe.io"], verbs: ["get"]},
			] @exact()
		}] @contains()
	}
}

"the check may get the server, the agents and the bundle, by name, and nothing else": test.#AddonRender & _m & {
	expect: components: "spire-verify-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "spire-verify"
			rules: [
				{apiGroups: ["apps"], resources: ["statefulsets"], resourceNames: ["spire-server"], verbs: ["get"]},
				{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: ["spire-agent"], verbs: ["get"]},
				{apiGroups: [""], resources: ["configmaps"], resourceNames: ["spire-bundle"], verbs: ["get"]},
			] @exact()
		}] @contains()
	}
}

"the guard knows the release it may take over": test.#AddonRender & _m & {
	expect: application: spec: {
		components: [{
			name: =~"^guard-[0-9a-f]{10}$"
			type: "task"
			properties: {
				cmd: ["/migrate", "-addon", "spire", "-phase", "guard", "-context", =~#""release":"spire".*"releaseNamespace":"spire-mgmt"|"releaseNamespace":"spire-mgmt".*"release":"spire""#] @exact()
			}
		}] @contains()
	}
}

"the check knows where the server and agents run": test.#AddonRender & _m & {
	expect: application: spec: {
		components: [{
			name: =~"^verify-[0-9a-f]{10}$"
			properties: {
				cmd: ["/migrate", "-addon", "spire", "-phase", "verify", "-context", =~#""serverNamespace":"spire-server","systemNamespace":"spire-system""#] @exact()
			}
		}] @contains()
	}
}

"no checks with chartInstall false": test.#AddonRender & _m & {
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{name: =~"^(guard|verify)-"}] @contains() @not()
	}
}
