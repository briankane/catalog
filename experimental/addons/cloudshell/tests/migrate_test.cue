import "vela/test"

_a: addon: ".."

"ships the two checks and nothing that changes the cluster": test.#AddonRender & _a & {
	expect: {
		components: "cloudshell-operator-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "cloudshell-operator-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "cloudshell-operator"}
			data: {
				"existing-install": =~"phase: guard"
				"operator-ready":   =~"phase: verify"
			} @exact()
		}]
		components: "cloudshell-migrate-access"?: _|_
	}
}

"the guard may list Deployments, and nothing else": test.#AddonRender & _a & {
	expect: components: "cloudshell-operator-guard-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}] @exact()
	}] @contains()
}

"the check may get the CRD and the operator by name and list pods": test.#AddonRender & _a & {
	expect: components: "cloudshell-operator-verify-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["cloudshells.cloudshell.cloudtty.io"], verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["cloudshell-operator-cloudtty-controller-manager"], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		] @exact()
	}] @contains()
}

"both checks are told the operator's names, the guard which release is the addon's": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "cloudshell-operator", "-phase", "guard", "-context", #"{"deployment":"cloudshell-operator-cloudtty-controller-manager","namespace":"vela-system","installWith":"vela","release":"cloudshell-operator"}"#] @exact()
	}, {
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "cloudshell-operator", "-phase", "verify", "-context", #"{"crd":"cloudshells.cloudshell.cloudtty.io","deployment":"cloudshell-operator-cloudtty-controller-manager","namespace":"vela-system","installWith":"vela"}"#] @exact()
	}] @contains()
}

"releaseName tells the guard which Helm release it takes over": test.#AddonRender & _a & {
	parameter: releaseName: "cloudshell-operator"
	expect: {
		components: "cloudshell-operator": properties: release: name: "cloudshell-operator"
		application: spec: components: [{name: =~"^guard-", properties: cmd: [_, _, _, _, _, _, =~#""release":"cloudshell-operator""#]}] @contains()
	}
}
