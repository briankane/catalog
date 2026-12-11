import "vela/test"

// An upgrade from 0.3.2 that clears its Loki for the chart, as the docs give it.
_from0x: {
	addon:           ".."
	previousVersion: "0.3.2"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "loki-migrations"?: _|_
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade within 1.x runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: components: "loki-migrations"?: _|_
}

"an upgrade from 0.3.2 without migration.enabled is refused, naming it and what's lost": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.3.2"
	expect: error: =~"upgrading from loki 0.3.2, which ran Loki itself: the chart can't install over it.*logs 0.3.2 kept aren't carried over.*Set migration.enabled=true"
}

"an upgrade from 0.3.2 with agentOnly installs no chart, so clears nothing": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.3.2"
	parameter: agentOnly: true
	expect: components: "loki-migrations"?: _|_
}

"an upgrade from 0.3.2 checks, then clears 0.3.2's Loki before the chart": _from0x & test.#AddonRender & {
	expect: {
		components: "loki-migrations": properties: objects: [{
			kind: "ConfigMap"
			data: {
				"detect-0x":         =~"kind: detect"
				"installed-by-0x":   =~"kind: guard"
				"vector-configs-0x": =~"kind: guard"
				"clear-0x":          =~"kind: migration"
			}
		}]
		application: spec: workflow: steps: [
			{name: "migrate-record", type: "loki-install-check", properties: check: "record"},
			{name: "migrate-pre", properties: policies: ["deploy-loki", "loki-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-loki", "loki-install"]},
			{name: "migrate-post", properties: policies: ["deploy-loki", "loki-migrate-post"]},
		] @contains()
	}
}

"the migrations may read and delete 0.3.2's Loki by name, and list vector-controller's Configs": _from0x & test.#AddonRender & {
	expect: components: "loki-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["loki"], verbs: ["get", "delete"]},
			{apiGroups: [""], resources: ["services", "configmaps"], resourceNames: ["loki"], verbs: ["get", "delete"]},
			{apiGroups: ["vector.oam.dev"], resources: ["configs"], verbs: ["list"]},
		] @exact()
	}] @contains()
}

"clearing 0.3.2's Loki can be switched off": _from0x & test.#AddonRender & {
	parameter: migration: "clear-0x": false
	expect: application: spec: components: [{name: =~"^loki-migrate-pre-", properties: cmd: [=~#""clear-0x":false"#] @contains()}] @contains()
}

"0.3.2's namespace and volume are orphaned, never deleted, whichever version runs": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "loki-keep-0x"
		properties: rules: [{
			selector: componentNames: ["addon-loki-ns", "loki-storage"]
			propagation: "orphan"
		}]
	}] @contains()
}

// 0.3.2's clusters placed its agents; 1.0.0's place Loki.

"an upgrade from 0.3.2 whose clusters leave out local is refused, saying what clusters means now": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.3.2"
	parameter: {clusters: ["spoke-1", "spoke-2"], migration: enabled: true}
	expect: error: =~"clusters now names where Loki runs, not where 0.3.2's agents ran.*add local"
}

"an upgrade from 0.3.2 whose clusters include local goes ahead": _from0x & test.#AddonRender & {
	parameter: clusters: ["local", "spoke-1"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-loki", properties: clusters: ["local", "spoke-1"]}] @contains()
}

"an upgrade from 0.3.2 with agentOnly and spokes' clusters installs nothing, so isn't refused": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.3.2"
	parameter: {agentOnly: true, clusters: ["spoke-1"]}
	expect: components: "loki"?: _|_
}

"clusters without local is fine on an upgrade within 1.x": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	parameter: clusters: ["spoke-1"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-loki", properties: clusters: ["spoke-1"]}] @contains()
}
