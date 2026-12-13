import "vela/test"

// An upgrade from 0.7.0 that takes over its release, as the docs give it.
_from0x: {
	addon:           ".."
	previousVersion: "0.7.0"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations, and the chart takes the addon's own release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"dex-migrate-access"?: _|_
			"dex-migrations"?:     _|_
			"dex-migrate"?:        _|_
			dex: {
				properties: release: name: "dex"
				inputs?: _|_
			}
		}
		application: spec: {
			components: [{name: =~"^dex-migrate"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
			policies: [{name: =~"^dex-(migrate|install$)"}] @contains() @not()
		}
	}
}

"an upgrade within 1.x runs no migrations, and the chart keeps reading its release from the record": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: {
		components: {
			"dex-migrate-access"?: _|_
			"dex-migrations"?:     _|_
			"dex-migrate": {
				properties: objects: [{kind: "ConfigMap", metadata: name: "dex-migrate", data: release: "dex"}]
				outputs: [{name: "dex-release", valueFrom: "output.data.release"}]
			}
			dex: inputs: [{from: "dex-release", parameterKey: "release.name"}]
		}
		application: spec: {
			components: [{name: =~"^dex-migrate-(pre|post)-"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
		}
	}
}

"an upgrade from 0.x without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.7.0"
	expect: error: =~"upgrading from dex 0.x: its HelmRelease vela-system/dex still manages the release dex.*Set migration.enabled=true.*or suspend the HelmRelease yourself and set releaseName=dex"
}

"an upgrade from 0.x naming the release it took over itself is not refused, and its checks still run": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.7.0"
	parameter: releaseName: "dex"
	expect: {
		components: dex: {
			properties: release: name: "dex"
			inputs?: _|_
		}
		application: spec: workflow: {
			steps: [{name: "migrate-pre"}] @contains()
		}
	}
}

"an upgrade from 0.x with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.7.0"
	parameter: chartInstall: false
	expect: {
		components: "dex-migrations"?: _|_
		components: "dex-migrate"?:    _|_
		application: spec: workflow?: _|_
	}
}

"an upgrade from 0.x runs the migrations before and after the chart, which reads its release from their record": _from0x & test.#AddonRender & {
	expect: {
		components: {
			"dex-migrations": properties: objects: [{
				kind: "ConfigMap"
				data: {
					"detect-0x":             =~"kind: detect"
					"release-managed-by-0x": =~"kind: guard"
					"takeover-0x":           =~"kind: migration"
				}
			}]
			dex: inputs: [{from: "dex-release", parameterKey: "release.name"}]
		}
		application: spec: workflow: {
			steps: [
				{name: "migrate-record"},
				{name: "migrate-pre", properties: policies: ["deploy-dex", "dex-migrate-pre"]},
				{name: "deploy", properties: policies: ["deploy-dex", "dex-install"]},
				{name: "migrate-post", properties: policies: ["deploy-dex", "dex-migrate-post"]},
			] @exact()
		}
	}
}

"the install deploy step applies the config Job and the logo with the chart": _from0x & test.#AddonRender & {
	expect: application: spec: {
		policies: [{
			name: "dex-install"
			properties: {
				selector: ["dex", "dex-resources", "dex-config-init-access", =~"^dex-config-init-[0-9a-f]{10}$", "dex-migrate"] @exact()
			}
		}] @contains()
	}
}

"on flux the takeover hands 0.x's HelmRelease to this version's, of the same name": _from0x & test.#AddonRender & {
	parameter: installWith: "flux"
	expect: {
		components: dex: properties: objects: [_, {kind: "HelmRelease", metadata: name: "dex", spec: {suspend: false, releaseName: "dex"}}]
		application: spec: workflow: {
			steps: [{name: "migrate-pre"}] @contains()
		}
	}
}

"the migrations read 0.x's HelmRelease dex in vela-system, with access to it alone": _from0x & test.#AddonRender & {
	expect: {
		components: "dex-migrate-access": properties: {
			objects: [{
				kind: "ClusterRole"
				rules: [{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], resourceNames: ["dex"], verbs: ["get", "patch"]}] @exact()
			}] @contains()
		}
		application: spec: {
			components: [{
				name: =~"^dex-migrate-pre-"
				properties: cmd: [_, _, _, _, _, _, "0.26.0", _, "https://charts.dexidp.io", _, "dex", "-params", _, "-context", =~#""namespace":"vela-system""#, _, _]
			}] @contains()
		}
	}
}

"the migration Jobs run hardened, and a switched-off migration is passed as off": _from0x & test.#AddonRender & {
	parameter: migration: "takeover-0x": false
	expect: application: spec: {
		components: [{
			name: =~"^dex-migrate-pre-[0-9a-f]{10}$"
			type: "task"
			properties: {
				restart: "OnFailure"
				cmd: [_, _, _, _, _, _, _, _, _, _, _, "-params", =~#""takeover-0x":false"#, _, _, _, _]
			}
			traits: [{type: "service-account", properties: name: "dex-migrate"}, {
				type: "json-patch"
				properties: {
					operations: [
						{path: "/spec/backoffLimit", value: 1000},
						{path: "/spec/template/spec/securityContext", value: runAsNonRoot: true},
						{path: "/spec/template/spec/containers/0/securityContext", value: {readOnlyRootFilesystem: true, allowPrivilegeEscalation: false}},
					] @contains()
				}
			}]
		}] @contains()
	}
}

"from 0.x the record starts empty, for the takeover to write the release": _from0x & test.#AddonRender & {
	expect: components: "dex-migrate": properties: objects: [{kind: "ConfigMap", metadata: {name: "dex-migrate", namespace: "vela-system"}, data?: _|_}]
}
