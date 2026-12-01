import "vela/test"

"may make and renew only its serving Secret": test.#AddonRender & {
	addon: ".."
	parameter: serviceTLS: true
	expect: components: "velaux-additional-privileges": properties: objects: [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: "kubevela:ux:server", namespace: "vela-system"}
		rules: [
			{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
			{apiGroups: [""], resources: ["secrets"], resourceNames: ["velaux-server-tls"], verbs: ["get", "update"]},
		] @contains()
	}] @contains()
}
