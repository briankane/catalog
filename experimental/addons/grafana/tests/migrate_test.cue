import "vela/test"

// An upgrade from 0.4.4 that takes over its Grafana, as the docs give it.
_from0x: {
	addon:           ".."
	previousVersion: "0.4.4"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "grafana-migrations"?: _|_
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade within 1.x runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: components: "grafana-migrations"?: _|_
}

"an upgrade from 0.4.4 without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.4.4"
	expect: error: =~"upgrading from grafana 0.4.4, which ran Grafana itself: the chart can't install over it.*Set migration.enabled=true"
}

"an upgrade from 0.4.4 with install false installs no chart, so takes nothing over": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.4.4"
	parameter: install: false
	expect: components: "grafana-migrations"?: _|_
}

"an upgrade from 0.4.4 takes Grafana over before the chart and cleans up after it": _from0x & test.#AddonRender & {
	expect: {
		components: "grafana-migrations": properties: objects: [{
			kind: "ConfigMap"
			data: {
				"detect-0x":                   =~"kind: detect"
				"installed-by-0x":             =~"kind: guard"
				"takeover-0x":                 =~"kind: migration"
				"recreate-0x":                 =~"\\nafter: rotate-default-password-0x\\n"
				"rotate-default-password-0x":  =~"\\nafter: takeover-0x\\n"
				"clean-up-0x":                 =~"\\nphase: post\\n"
			}
		}]
		application: spec: workflow: steps: [
			{name: "migrate-pre", properties: policies: ["deploy-grafana", "grafana-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-grafana", "grafana-install"]},
			{name: "migrate-post", properties: policies: ["deploy-grafana", "grafana-migrate-post"]},
		] @contains()
	}
}

"the upgrade deploys the copy, the endpoint Job and their access with the chart": _from0x & test.#AddonRender & {
	expect: application: spec: policies: [{
		name: "grafana-install"
		properties: selector: ["grafana", "grafana-admin-copy-access", =~"^grafana-admin-copy-[0-9a-f]{10}$", "grafana-endpoint-access", =~"^grafana-endpoint-[0-9a-f]{10}$", ...]
	}] @contains()
}

"the takeover's access names what it stamps, recreates, rotates and deletes": _from0x & test.#AddonRender & {
	expect: components: "grafana-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: [""], resources: ["services"], resourceNames: ["grafana"], verbs: ["get", "patch"]},
			{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["grafana"], verbs: ["get", "patch"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["grafana"], verbs: ["get", "delete"]},
			{apiGroups: [""], resources: ["secrets"], resourceNames: ["grafana.default", "grafana.grafana-vela"], verbs: ["get", "delete"]},
		] @contains()
	}] @contains()
}

"another grafanaName is the admin Secret the migrations may rotate": _from0x & test.#AddonRender & {
	parameter: grafanaName: "ops"
	expect: components: "grafana-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{resources: ["secrets"], resourceNames: ["grafana.ops", "grafana.grafana-vela"]}] @contains()
	}] @contains()
}

"0.4.4's prism Grafana and namespace are orphaned, never deleted, whichever version runs": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "grafana-keep-0x"
		properties: rules: [{
			selector: componentNames: ["grafana-access", "addon-grafana-ns"]
			propagation: "orphan"
		}]
	}] @contains()
}

"rotating 0.4.4's default password can be switched off": _from0x & test.#AddonRender & {
	parameter: migration: "rotate-default-password-0x": false
	expect: application: spec: components: [{name: =~"^grafana-migrate-pre-", properties: cmd: [=~#""rotate-default-password-0x":false"#] @contains()}] @contains()
}
