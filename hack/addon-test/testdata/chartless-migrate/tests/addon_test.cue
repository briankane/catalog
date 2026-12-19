import "vela/test"

// An addon with no chart whose 1.x installed it through a chart: an upgrade from 1.x runs the runner's phases around
// the deploy, with the version the addon installs as the target and no release to record.

"a fresh install runs the guard and the deploy, and no runner": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "gadget-migrate"?:        _|_
		components: "gadget-migrate-access"?: _|_
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}] @exact()
	}
}

"an upgrade from 1.x runs the guard, then the record, pre, deploy and post phases": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: application: spec: workflow: steps: [
		{name: "guard"},
		{name: "guard-clean-up"},
		{name: "migrate-record", type: "chartless-migrate-install-check", properties: {check: "record", record: "gadget-migrate", policies: ["deploy-gadget"]}},
		{name: "migrate-pre", type: "deploy", properties: policies: ["deploy-gadget", "gadget-migrate-pre"]},
		{name: "deploy", type: "deploy", properties: policies: ["deploy-gadget", "gadget-install"]},
		{name: "migrate-post", type: "deploy", properties: policies: ["deploy-gadget", "gadget-migrate-post"]},
	] @exact()
}

"the pre phase's Job targets the version the addon installs, with no chart or release to name": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: application: spec: components: [{
		name: =~"^migrate-pre-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["gadget-migrate-access", "gadget-migrations"] @exact()
		properties: cmd: ["/migrate", "-addon", "gadget", "-phase", "pre", "-target", "2.0.0", "-params", #"{"enabled":false,"retire-1x":true}"#, "-context", #"{"namespace":"gadget-system","installWith":"vela","record":{"name":"gadget-migrate","namespace":"vela-system"}}"#] @exact()
	}, {
		name: =~"^migrate-post-[0-9a-f]{10}$"
		properties: cmd: ["/migrate", "-addon", "gadget", "-phase", "post", "-target", "2.0.0", _, _, _, _] @exact()
	}] @contains()
}

"the record holds no release and gives no output: there is no chart for one": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: components: "gadget-migrate": {
		properties: objects: [{kind: "ConfigMap", metadata: {name: "gadget-migrate", namespace: "vela-system"}, data?: _|_}] @exact()
		outputs?: _|_
	}
}

"the deploy step applies the addon's own components and the record": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: application: spec: policies: [
		{type: "override", name: "gadget-migrate-pre", properties: selector: ["gadget-migrate-access", "gadget-migrations", =~"^migrate-pre-"] @exact()},
		{type: "override", name: "gadget-install", properties: selector: ["gadget-crds-access", =~"^gadget-crds-[0-9a-f]{10}$", "gadget-operator", "gadget-migrate"] @exact()},
		{type: "override", name: "gadget-migrate-post", properties: selector: [=~"^migrate-post-"] @exact()},
	] @contains()
}

"the runner's account may change what the entries name, by name": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: components: "gadget-migrate-access": properties: objects: [
		{kind: "ServiceAccount", metadata: {name: "gadget-migrate", namespace: "vela-system"}},
		{kind: "Role"},
		{kind: "RoleBinding"},
		{kind: "ClusterRole", metadata: name: "gadget-migrate", rules: [{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], resourceNames: ["gadget"], verbs: ["get", "delete"]}] @exact()},
		{kind: "ClusterRoleBinding"},
	] @exact()
}

"migration.enabled and the entry's switch reach the runner": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.2.0"
	parameter: migration: {enabled: true, "retire-1x": false}
	expect: application: spec: components: [{
		name: =~"^migrate-pre-"
		properties: cmd: [_, _, _, _, _, _, _, "-params", #"{"enabled":true,"retire-1x":false}"#, _, _] @exact()
	}] @contains()
}

"an upgrade within 2.x runs no runner and keeps no record": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	expect: {
		components: "gadget-migrate"?:        _|_
		components: "gadget-migrate-access"?: _|_
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}] @exact()
	}
}

"attaching migrations runs the runner on a fresh install too": test.#AddonRender & {
	addon: ".."
	parameter: migration: attach: ["mine"]
	expect: {
		components: "gadget-migrate-access": properties: objects: [_, {kind: "Role", rules: [{resourceNames: ["gadget-migrations", "mine"]}, _]}, _, _, _] @exact()
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "migrate-record"}, {name: "migrate-pre"}, {name: "deploy"}, {name: "migrate-post"}] @exact()
	}
}

"with the operator off there is nothing to migrate": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	parameter: installOperator: false
	expect: {
		components: "gadget-migrate"?:        _|_
		components: "gadget-migrate-access"?: _|_
		application: spec: workflow: steps: [{name: "deploy"}] @exact()
	}
}
