import "vela/test"

// An upgrade from 3.1.2 that uninstalls its release, as the docs give it.
_from3x: {
	addon:           ".."
	previousVersion: "3.1.2"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations, and renders no record": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"trivy-operator-migrate-access"?: _|_
			"trivy-operator-migrations"?:     _|_
			"trivy-operator-migrate"?:        _|_
		}
		application: spec: {
			components: [{name: =~"^trivy-operator-migrate"}] @contains() @not()
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade within 4.x runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "4.0.0"
	expect: {
		components: "trivy-operator-migrations"?: _|_
		application: spec: {
			components: [{name: =~"^trivy-operator-migrate-(pre|post)-"}] @contains() @not()
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade from 3.1.2 without migration.enabled is refused, naming it and the way round": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.1.2"
	expect: error:   =~"upgrading from trivy-operator 3\\.1\\.2, whose Flux release trivy-system-aqua-trivy-system-helm holds the ClusterRoles, ConfigMaps and Secrets the new chart makes.*Set migration\\.enabled=true.*or disable 3\\.1\\.2 first and enable this version fresh"
}

"an upgrade from 3.1.2 into another namespace is refused, as the migrations read the old release where it was": _from3x & test.#AddonRender & {
	parameter: namespace:       "security"
	previousParameters: namespace: "trivy-system"
	expect: error: =~"3\\.1\\.2 runs Trivy Operator in trivy-system: upgrade with namespace=trivy-system, and move it afterwards"
}

"an upgrade from 3.1.2 that kept its own namespace is let through": _from3x & test.#AddonRender & {
	parameter: namespace:       "security"
	previousParameters: namespace: "security"
	expect: components: "trivy-operator": properties: release: namespace: "security"
}

"an upgrade from 3.1.2 with chartInstall false runs nothing": test.#AddonRender & {
	addon:           ".."
	previousVersion: "3.1.2"
	parameter: chartInstall: false
	expect: components: "trivy-operator-migrations"?: _|_
}

"an upgrade from 3.1.2 uninstalls its release before the chart, on every cluster": _from3x & test.#AddonRender & {
	expect: {
		components: "trivy-operator-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: labels: "addons.oam.dev/migrations-for": "trivy-operator"
			data: {
				"detect-3x":       =~"kind: detect"
				"flux-running-3x": =~"kind: guard"
				"uninstall-3x":    =~"kind: migration"
			} @exact()
		}]
		application: spec: workflow: steps: [
			{name: "migrate-pre", properties: policies: ["deploy-trivy-operator", "trivy-operator-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-trivy-operator", "trivy-operator-install"]},
			{name: "migrate-post", properties: policies: ["deploy-trivy-operator", "trivy-operator-migrate-post"]},
			{name: "deploy-hub", properties: policies: ["deploy-trivy-operator-hub", "trivy-operator-hub"]},
		] @contains()
	}
}

"the upgrade deploys the CRDs Job with the chart": _from3x & test.#AddonRender & {
	expect: application: spec: policies: [{
		name: "trivy-operator-install"
		properties: selector: ["trivy-operator", "trivy-operator-crds-access", =~"^trivy-operator-crds-[0-9a-f]{10}$", ...]
	}] @contains()
}

"the uninstall's access names the old HelmRelease and Flux's helm-controller, and no Secret": _from3x & test.#AddonRender & {
	expect: components: "trivy-operator-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["helm.toolkit.fluxcd.io"], resources: ["helmreleases"], resourceNames: ["aqua-trivy-system-helm"], verbs: ["get", "delete"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["fluxcd-helm-controller", "helm-controller"], verbs: ["get"]},
		] @contains()
	}] @contains()
}

"the migrations' access reads no Secret": _from3x & test.#AddonRender & {
	expect: components: "trivy-operator-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{resources: ["secrets"]}] @contains() @not()
	}] @contains()
}

"the uninstall can be switched off, leaving the old release to remove by hand": _from3x & test.#AddonRender & {
	parameter: migration: "uninstall-3x": false
	expect: application: spec: components: [{name: =~"^trivy-operator-migrate-pre-", properties: cmd: [=~#""uninstall-3x":false"#] @contains()}] @contains()
}
