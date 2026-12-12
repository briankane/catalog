import "vela/test"

// An upgrade from 1.1.3 that takes over its release, as the docs give it.
_from113: {
	addon:           ".."
	previousVersion: "1.1.3"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations, and the chart takes the addon's own release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"terraform-controller-migrate-access"?: _|_
			"terraform-controller-migrations"?:     _|_
			"terraform-controller-migrate"?:        _|_
			"terraform-controller": {
				properties: release: name: "terraform-controller"
				inputs?: _|_
			}
		}
		application: spec: {
			components: [{name: =~"^terraform-controller-migrate"}] @contains() @not()
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade within 2.x runs no migrations, and the chart keeps reading its release from the record": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	expect: {
		components: {
			"terraform-controller-migrations"?: _|_
			"terraform-controller-migrate": properties: objects: [{kind: "ConfigMap", metadata: name: "terraform-controller-migrate", data: release: "terraform-controller"}]
			"terraform-controller": inputs: [{from: "terraform-controller-release", parameterKey: "release.name"}]
		}
		application: spec: {
			components: [{name: =~"^terraform-controller-migrate-(pre|post)-"}] @contains() @not()
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade from 1.1.3 without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.1.3"
	expect: error:   =~"upgrading from terraform-controller 1\\.1\\.3: its HelmRelease vela-system/terraform-controller still manages the release terraform-controller, .*Set migration\\.enabled=true.*set releaseName=terraform-controller"
}

"an upgrade from 1.1.3 naming the release it took over itself is not refused, and its checks still run": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.1.3"
	parameter: releaseName: "terraform-controller"
	expect: application: spec: workflow: steps: [{name: "migrate-pre"}] @contains()
}

"an upgrade from 1.1.3 with chartInstall false runs nothing": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.1.3"
	parameter: chartInstall: false
	expect: components: "terraform-controller-migrations"?: _|_
}

"an upgrade from 1.1.3 runs the migrations around the chart, the CRDs Job inside the deploy": _from113 & test.#AddonRender & {
	expect: {
		components: {
			"terraform-controller-migrate-access": properties: objects: [{
				kind: "ClusterRole"
				rules: [{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], resourceNames: ["terraform-controller"], verbs: ["get", "patch"]}]
			}] @contains()
			"terraform-controller-migrations": properties: objects: [{
				kind: "ConfigMap"
				// The runner matches attached migrations by the release's component name, not the addon's.
				metadata: labels: "addons.oam.dev/migrations-for": "terraform-controller"
				data: {
					"detect-1x":             =~"kind: detect"
					"release-managed-by-1x": =~"kind: guard"
					"takeover-1x":           =~"kind: migration"
				}
			}]
			"terraform-controller-migrate": outputs: [{name: "terraform-controller-release", valueFrom: "output.data.release"}]
			"terraform-controller": inputs: [{from: "terraform-controller-release", parameterKey: "release.name"}]
		}
		application: spec: workflow: steps: [
			{name: "migrate-record"},
			{name: "migrate-pre", properties: policies: ["deploy-terraform", "terraform-controller-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-terraform", "terraform-controller-install"]},
			{name: "migrate-post", properties: policies: ["deploy-terraform", "terraform-controller-migrate-post"]},
			{name: "crate-terraform", type: "apply-component"},
		]
		application: spec: policies: [{
			name: "terraform-controller-install"
			properties: selector: ["terraform-controller-crds-access", =~"^terraform-controller-crds-[0-9a-f]{10}$", "terraform-controller"] @contains()
		}] @contains()
	}
}

"each migration is on by default and can be switched off": _from113 & test.#AddonRender & {
	parameter: migration: "takeover-1x": false
	expect: application: spec: components: [{
		name: =~"^terraform-controller-migrate-pre-"
		properties: cmd: [_, _, _, _, _, _, _, _, _, _, _, "-params", #"{"enabled":true,"takeover-1x":false}"#, _, _, _, _]
	}] @contains()
}

"1.1.3's values carry over, and its upgradeCRD is accepted and ignored": _from113 & test.#AddonRender & {
	parameter: {upgradeCRD: true, values: githubBlocked: "'true'"}
	expect: components: "terraform-controller": properties: {
		options: includeCRDs: false
		values: {githubBlocked: "'true'", backend: namespace: "vela-system", upgradeCRD?: _|_}
	}
}
