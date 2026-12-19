import "vela/test"

// The addon has no chart, so no migrations: guards ahead of the deploy and a check after it, on every install.

"ships the three checks and nothing that changes the cluster": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "vitess-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "vitess-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "vitess"}
			data: {
				"existing-install":  =~"phase: guard"
				"namespaces-exist": =~"phase: guard"
				"operator-ready":   =~"phase: verify"
			} @exact()
		}]
		components: "vitess-migrate-access"?: _|_
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard may list Deployments, for an operator under any name, and get the cluster-wide objects an install makes, by name": test.#AddonRender & {
	addon: ".."
	expect: components: "vitess-guard-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "vitess-guard"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles", "clusterrolebindings"], resourceNames: ["vitess-operator"], verbs: ["get"]},
			{apiGroups: ["scheduling.k8s.io"], resources: ["priorityclasses"], resourceNames: ["vitess-operator-control-plane", "vitess"], verbs: ["get"]},
		] @exact()
	}] @contains()
}

"the guard may get each namespace listed, by name, which the addon doesn't make": test.#AddonRender & {
	addon: ".."
	parameter: namespaces: ["payments", "vitess"]
	expect: {
		components: "vitess-guard-access": properties: objects: [{
			kind: "ClusterRole"
			rules: [_, _, _, {apiGroups: [""], resources: ["namespaces"], resourceNames: ["payments"] @exact(), verbs: ["get"]}] @exact()
		}] @contains()
		application: spec: components: [{name: =~"^guard-", properties: cmd: [_, _, _, _, _, _, #"{"namespace":"vitess-system","installWith":"vela","namespaces":["payments"]}"#]}] @contains()
	}
}

"the check may get the CRDs, the operator and its leader lock by name, and list pods": test.#AddonRender & {
	addon: ".."
	expect: components: "vitess-verify-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "vitess-verify"
		rules: [
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: [
				"etcdlockservers.planetscale.com", "vitessbackups.planetscale.com", "vitessbackupschedules.planetscale.com", "vitessbackupstorages.planetscale.com",
				"vitesscells.planetscale.com", "vitessclusters.planetscale.com", "vitesskeyspaces.planetscale.com", "vitessshards.planetscale.com",
			] @exact(), verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["vitess-operator"], verbs: ["get"]},
			{apiGroups: [""], resources: ["configmaps"], resourceNames: ["vitess-operator-lock"], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		] @exact()
	}] @contains()
}

"both checks run from the addon-migrate image, with what each needs to know": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		properties: cmd: ["/migrate", "-addon", "vitess", "-phase", "guard", "-context", #"{"namespace":"vitess-system","installWith":"vela","namespaces":[]}"#] @exact()
	}, {
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "vitess", "-phase", "verify", "-context", =~#"^\{"crds":\["etcdlockservers.planetscale.com",.*\],"namespace":"vitess-system","installWith":"vela"\}$"#] @exact()
	}] @contains()
}
