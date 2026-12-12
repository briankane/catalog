import "vela/test"

// An upgrade from 0.7.3 that takes over its objects, as the docs give it.
_from0x: {
	addon:           ".."
	previousVersion: "v0.7.3"
	parameter: migration: enabled: true
}

_access: [
	{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["vela-workflow"], verbs: ["get", "patch"]},
	{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["vela-workflow"], verbs: ["get", "patch"]},
	{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: ["vela-workflow:leader-election-role"], verbs: ["get", "patch", "escalate", "bind"]},
	{apiGroups: ["rbac.authorization.k8s.io"], resources: ["rolebindings"], resourceNames: ["vela-workflow:leader-election-rolebinding"], verbs: ["get", "patch"]},
	{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["vela-workflow:manager-rolebinding"], verbs: ["get", "patch"]},
	// Updating a binding is checked against the role it grants.
	{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["cluster-admin"], verbs: ["bind"]},
]

"a fresh install runs no migrations and keeps no 0.7 objects": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"vela-workflow-migrate-access"?: _|_
			"vela-workflow-migrations"?:     _|_
			"vela-workflow-migrate"?:        _|_
		}
		application: spec: {
			policies: [{name: "vela-workflow-keep-0x"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
		}
	}
}

"an upgrade within 1.x runs no migrations and keeps no 0.7 objects": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.8.1"
	parameter: version:          "0.8.2"
	expect: {
		components: "vela-workflow-migrations"?: _|_
		application: spec: {
			policies: [{name: "vela-workflow-keep-0x"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
		}
	}
}

"an upgrade from v0.7.3 without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "v0.7.3"
	expect: error: =~"upgrading from vela-workflow 0.7, which applied the controller's manifests itself: the chart can't install over them\\. Set migration.enabled=true"
}

"an upgrade from v0.7.3 with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "v0.7.3"
	parameter: chartInstall: false
	expect: {
		components: "vela-workflow-migrations"?: _|_
		application: spec: workflow?: {
			steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade from v0.7.3 under another release name is refused": _from0x & test.#AddonRender & {
	parameter: releaseName: "workflow"
	expect: error:          =~"0\\.7's objects are named for vela-workflow, and the chart names them after the release: leave releaseName unset"
}

"an upgrade from v0.7.3 detects, guards and takes over before the chart": _from0x & test.#AddonRender & {
	expect: {
		components: "vela-workflow-migrations": properties: objects: [{
			kind: "ConfigMap"
			data: {
				"detect-0x":       =~"kind: detect"
				"installed-by-0x": =~"kind: guard"
				"takeover-0x":     =~"kind: migration"
			} @exact()
		}]
		components: "vela-workflow-migrate-access": properties: objects: [_, _, _, {kind: "ClusterRole", rules: _access @exact()}, _]
		application: spec: workflow: {
			steps: [
				{name: "migrate-record"},
				{name: "migrate-pre", properties: policies: ["deploy-vela-workflow", "vela-workflow-migrate-pre"]},
				{name: "deploy", properties: policies: ["deploy-vela-workflow", "vela-workflow-install"]},
				{name: "migrate-post", properties: policies: ["deploy-vela-workflow", "vela-workflow-migrate-post"]},
			] @exact()
		}
	}
}

"an upgrade from v0.7.3 lets go of 0.7.3's components rather than deleting what the chart now owns": _from0x & test.#AddonRender & {
	expect: application: spec: {
		policies: [{
			type: "garbage-collect"
			name: "vela-workflow-keep-0x"
			properties: {
				rules: [{
					selector: {
						componentTypes: ["k8s-objects"]
						componentNames: ["vela-workflow", "vela-workflow-additional-privileges", "workflowrun-crd"]
					} @exact()
					propagation: "orphan"
				}] @exact()
			}
		}] @contains()
	}
}

"the deploy step between the phases applies the CRDs Job too": _from0x & test.#AddonRender & {
	expect: application: spec: {
		policies: [{
			name: "vela-workflow-install"
			properties: selector: ["vela-workflow", "vela-workflow-crds-access", =~"^vela-workflow-crds-[0-9a-f]{10}$", "vela-workflow-migrate"]
		}] @contains()
	}
}
