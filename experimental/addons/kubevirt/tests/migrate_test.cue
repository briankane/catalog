import "vela/test"

// The addon has no chart, so no migrations: a guard ahead of the deploy and a check after it, both on every install.

"ships the two checks and nothing that changes the cluster": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "kubevirt-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "kubevirt-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "kubevirt"}
			data: {
				"existing-install": =~"phase: guard"
				kvm:                =~"phase: verify"
			} @exact()
		}]
		components: "kubevirt-migrate-access"?: _|_
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard may only get the operators and custom resources an install makes, by name": test.#AddonRender & {
	addon: ".."
	expect: components: "kubevirt-guard-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "kubevirt-guard"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["virt-operator", "cdi-operator"], verbs: ["get"]},
			{apiGroups: ["kubevirt.io"], resources: ["kubevirts"], resourceNames: ["kubevirt"], verbs: ["get"]},
			{apiGroups: ["cdi.kubevirt.io"], resources: ["cdis"], resourceNames: ["cdi"], verbs: ["get"]},
		] @exact()
	}] @contains()
}

"the check may list nodes and get the two custom resources, by name, and nothing else": test.#AddonRender & {
	addon: ".."
	expect: components: "kubevirt-verify-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "kubevirt-verify"
		rules: [
			{apiGroups: [""], resources: ["nodes"], verbs: ["list"]},
			{apiGroups: ["kubevirt.io"], resources: ["kubevirts"], resourceNames: ["kubevirt"], verbs: ["get"]},
			{apiGroups: ["cdi.kubevirt.io"], resources: ["cdis"], resourceNames: ["cdi"], verbs: ["get"]},
		] @exact()
	}] @contains()
}

_hardened: [{type: "service-account"}, {
	type: "json-patch"
	properties: operations: [
		{path: "/spec/backoffLimit", value: 1000},
		{path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, seccompProfile: type: "RuntimeDefault"}},
		{path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}},
		{path: "/metadata/finalizers", value: ["foregroundDeletion"]},
	]
}]

"both checks run hardened, retrying until KubeVirt is up, with what each needs to know": test.#AddonRender & {
	addon: ".."
	parameter: cdi: false
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		properties: {
			image:   "ghcr.io/kubevela/addon-migrate:latest"
			restart: "OnFailure"
			cmd: ["/migrate", "-addon", "kubevirt", "-phase", "guard", "-context", #"{"cdi":false,"namespace":"kubevirt","installWith":"vela"}"#] @exact()
		}
		traits: _hardened @exact()
	}, {
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "kubevirt", "-phase", "verify", "-context", #"{"cdi":false,"emulation":false,"namespace":"kubevirt","installWith":"vela"}"#] @exact()
		traits: _hardened @exact()
	}] @contains()
}

"migration.image runs both checks from a mirror": test.#AddonRender & {
	addon: ".."
	parameter: migration: image: "registry.example.com/kubevela/addon-migrate:v1"
	expect: application: spec: components: [
		{name: =~"^guard-", properties: image: "registry.example.com/kubevela/addon-migrate:v1"},
		{name: =~"^verify-", properties: image: "registry.example.com/kubevela/addon-migrate:v1"},
	] @contains()
}

"the checks run on every cluster KubeVirt installs on": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["metal-eu"]
	expect: application: spec: workflow: steps: [
		{name: "guard", properties: policies: ["deploy-kubevirt", "kubevirt-guard"]},
		{name: "verify", properties: policies: ["deploy-kubevirt", "kubevirt-verify"]},
	] @contains()
}

"a parameter the checks read makes a new Job, so they run again": test.#AddonRender & {
	addon: ".."
	parameter: emulation: true
	expect: application: spec: components: [{name: "verify-2af834885e"}] @contains() @not()
}
