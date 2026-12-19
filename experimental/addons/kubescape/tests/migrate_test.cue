import "vela/test"

// No earlier version of the addon exists, so no migrations: a guard ahead of the deploy and a check after it, both on
// every install.
_m: addon: ".."

"ships the two checks and nothing that changes the cluster": test.#AddonRender & _m & {
	expect: {
		components: "kubescape-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "kubescape-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "kubescape"}
			data: {
				"existing-install":  =~"phase: guard"
				"storage-available": =~"phase: verify"
			} @exact()
		}]
		application: spec: {
			components: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"the guard may only list Deployments, and read the storage's APIService by name": test.#AddonRender & _m & {
	expect: components: "kubescape-guard-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "kubescape-guard"
			rules: [
				{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
				{apiGroups: ["apiregistration.k8s.io"], resources: ["apiservices"], resourceNames: ["v1beta1.spdx.softwarecomposition.kubescape.io"], verbs: ["get"]},
			] @exact()
		}] @contains()
	}
}

"the check may get the APIService and the storage, by name, and nothing else": test.#AddonRender & _m & {
	expect: components: "kubescape-verify-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "kubescape-verify"
			rules: [
				{apiGroups: ["apiregistration.k8s.io"], resources: ["apiservices"], resourceNames: ["v1beta1.spdx.softwarecomposition.kubescape.io"], verbs: ["get"]},
				{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["storage"], verbs: ["get"]},
			] @exact()
		}] @contains()
	}
}

"no checks with chartInstall false": test.#AddonRender & _m & {
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{name: =~"^(guard|verify)-"}] @contains() @not()
	}
}
