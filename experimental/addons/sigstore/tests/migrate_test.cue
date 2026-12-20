import "vela/test"

// No earlier version of the addon exists, so no migrations: a guard ahead of the deploy and a check after it, both on
// every install. The shared install names them after the release, policy-controller.
_m: addon: ".."

"ships the two checks and nothing that changes the cluster": test.#AddonRender & _m & {
	expect: {
		components: "policy-controller-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "policy-controller-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "policy-controller"}
			data: {
				"existing-install": =~"phase: guard"
				"admission-ready":  =~"phase: verify"
			} @exact()
		}]
		application: spec: {
			components: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"the guard may only get policy-controller's webhooks, by name": test.#AddonRender & _m & {
	expect: components: "policy-controller-guard-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "policy-controller-guard"
			rules: [
				{apiGroups: ["admissionregistration.k8s.io"], resources: ["mutatingwebhookconfigurations", "validatingwebhookconfigurations"], resourceNames: ["policy.sigstore.dev", "defaulting.clusterimagepolicy.sigstore.dev", "validating.clusterimagepolicy.sigstore.dev"], verbs: ["get"]},
			] @exact()
		}] @contains()
	}
}

"the check may get the webhook's Deployment and pod webhook by name, and list endpoints": test.#AddonRender & _m & {
	expect: components: "policy-controller-verify-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "policy-controller-verify"
			rules: [
				{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["policy-controller-webhook"], verbs: ["get"]},
				{apiGroups: ["discovery.k8s.io"], resources: ["endpointslices"], verbs: ["list"]},
				{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: ["policy.sigstore.dev"], verbs: ["get"]},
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
				cmd: ["/migrate", "-addon", "policy-controller", "-phase", "guard", "-context", =~#""releaseNamespace":"cosign-system","release":"policy-controller""#] @exact()
			}
		}] @contains()
	}
}

"the check knows where the webhook runs": test.#AddonRender & _m & {
	expect: application: spec: {
		components: [{
			name: =~"^verify-[0-9a-f]{10}$"
			properties: {
				cmd: ["/migrate", "-addon", "policy-controller", "-phase", "verify", "-context", =~#""namespace":"cosign-system""#] @exact()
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
