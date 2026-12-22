import "vela/test"

_a: addon: ".."

// The first version of the addon, so no migrations: guards ahead of the deploy and a check after it, on every install.

"ships the three checks and nothing that changes the cluster": test.#AddonRender & _a & {
	expect: {
		components: "mysql-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "mysql-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "mysql"}
			data: {
				"existing-install": =~"phase: guard"
				"namespaces-exist": =~"phase: guard"
				"operator-ready":   =~"phase: verify"
			} @exact()
		}]
		components: "mysql-migrate-access"?: _|_
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"the guard may list Deployments only, for an operator under any name, with mysql alone": test.#AddonRender & _a & {
	expect: components: "mysql-guard-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}] @exact()
	}] @contains()
}

"the check may get the four CRDs and the operator by name, and list pods": test.#AddonRender & _a & {
	expect: components: "mysql-verify-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: [
				"perconaservermysqlbackups.ps.percona.com", "perconaservermysqlclustersets.ps.percona.com",
				"perconaservermysqlrestores.ps.percona.com", "perconaservermysqls.ps.percona.com",
			] @exact(), verbs: ["get"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["mysql-operator"], verbs: ["get"]},
			{apiGroups: [""], resources: ["pods"], verbs: ["list"]},
		] @exact()
	}] @contains()
}

"both checks run from the addon-migrate image, with what each needs to know": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^guard-[0-9a-f]{10}$"
		type: "task"
		properties: cmd: ["/migrate", "-addon", "mysql", "-phase", "guard", "-context", #"{"namespace":"mysql-system","installWith":"vela","namespaces":[],"release":"mysql"}"#] @exact()
	}, {
		name: =~"^verify-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "mysql", "-phase", "verify", "-context", =~#"^\{"crds":\["perconaservermysqlbackups.ps.percona.com",.*\],"deployment":"mysql-operator","namespace":"mysql-system","installWith":"vela"\}$"#] @exact()
	}] @contains()
}

"a migration of your own deploys everything the addon does between its phases": test.#AddonRender & _a & {
	parameter: migration: attach: ["mine"]
	expect: application: spec: {
		policies: [{name: "mysql-install", type: "override", properties: selector: ["mysql-system-namespace", "mysql-namespace", "mysql-rbac", "mysql", "mysql-crds-access", =~"^mysql-crds-", "mysql-policies", "mysql-in-use", _] @exact()}] @contains()
	}
}

"releaseName tells the guard which release it takes over": test.#AddonRender & _a & {
	parameter: releaseName: "ps-operator"
	expect: application: spec: components: [{name: =~"^guard-", properties: cmd: [_, _, _, _, _, _, #"{"namespace":"mysql-system","installWith":"vela","namespaces":[],"release":"ps-operator"}"#]}] @contains()
}
