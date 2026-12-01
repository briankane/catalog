import "vela/test"

"the portal keeps its own branding": test.#AddonRender & {
	addon: ".."
	expect: components: "velaux-portal-additional-privileges": properties: {
		objects: [{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: "kubevela:ux:portal", namespace: "vela-system"}
			rules: [
				{apiGroups: [""], resources: ["configmaps"], verbs: ["create"]},
				{apiGroups: [""], resources: ["configmaps"], resourceNames: ["velaux-portal-configuration"], verbs: ["update"]},
			] @contains()
		}] @contains()
	}
}
