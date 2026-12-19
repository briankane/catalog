import "vela/test"

// No earlier version of the addon exists, so no migrations: a guard ahead of the deploy and a check after it, both on
// every install.

_a: addon: ".."

"ships the two checks and nothing that changes the cluster": test.#AddonRender & _a & {
	expect: {
		components: "lws-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "lws-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "lws"}
			data: {
				"existing-install": =~"phase: guard"
				"lws-ready":        =~"phase: verify"
			} @exact()
		}]
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard may only list Deployments": test.#AddonRender & _a & {
	expect: components: "lws-guard-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "lws-guard"
		rules: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}] @exact()
	}] @contains()
}

"the guard knows the controller's namespace and release": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		properties: cmd: ["/migrate", "-addon", "lws", "-phase", "guard", "-context", =~#""controllerNamespace":"lws-system""# & =~#""release":"lws""#] @exact()
	}] @contains()
}

"the check may get the controller, the three CRDs and the two webhook configurations, by name, and nothing else": test.#AddonRender & _a & {
	expect: components: "lws-verify-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "lws-verify"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["lws-controller-manager"], verbs: ["get"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: [
				"disaggregatedsetrolescalers.disaggregatedset.x-k8s.io",
				"disaggregatedsets.disaggregatedset.x-k8s.io",
				"leaderworkersets.leaderworkerset.x-k8s.io",
			], verbs: ["get"]},
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["mutatingwebhookconfigurations"], resourceNames: ["lws-mutating-webhook-configuration"], verbs: ["get"]},
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: ["lws-validating-webhook-configuration"], verbs: ["get"]},
		] @exact()
	}] @contains()
}

"the check reads what it waits on from its context": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "lws", "-phase", "verify", "-context", =~#""controllerName":"lws-controller-manager""# & =~#""webhooks":\[\{"kind":"MutatingWebhookConfiguration","name":"lws-mutating-webhook-configuration"\}"#] @exact()
	}] @contains()
}

"no checks with chartInstall false": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: application: spec: components: [{name: =~"^(guard|verify)-"}] @contains() @not()
}
