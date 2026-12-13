import "vela/test"

// An upgrade from 1.4.0 that takes over the release it installed through the fluxcd addon, as the docs give it.
_from1x: {
	addon:           ".."
	previousVersion: "1.4.0"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations, keeps no earlier namespace, and the chart takes the addon's own release": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"flink-migrate-access"?: _|_
			"flink-migrations"?:     _|_
			"flink-migrate"?:        _|_
			flink: {
				properties: release: name: "flink"
				inputs?: _|_
			}
		}
		application: spec: {
			workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
			policies: [{name: "flink-keep-1x"}] @contains() @not()
		}
	}
}

"an upgrade within 2.x runs no migrations and keeps no earlier namespace": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	expect: {
		components: "flink-migrations"?: _|_
		components: "flink-migrate": properties: objects: [{kind: "ConfigMap", data: release: "flink"}]
		application: spec: {
			workflow: steps: [{name: =~"^migrate-(pre|post)$"}] @contains() @not()
			policies: [{name: "flink-keep-1x"}] @contains() @not()
		}
	}
}

"an upgrade from 1.4.0 without migration.enabled is refused, naming it and the release": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.4.0"
	expect: error: =~"upgrading from flink addon 1\\.4\\.0: its HelmRelease flink-operator/flink-operator-helm still manages the release flink-operator-flink-operator-helm.*Set migration\\.enabled=true.*releaseName=flink-operator-flink-operator-helm"
}

"the refusal names the 1.4.0 namespace's HelmRelease and release": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.4.0"
	previousParameters: namespace: "streaming"
	parameter: namespace: "streaming"
	expect: error: =~"HelmRelease streaming/flink-operator-helm still manages the release streaming-flink-operator-helm"
}

"an upgrade from 1.4.0 naming the release it took over itself is not refused, and its checks still run": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.4.0"
	parameter: releaseName: "flink-operator-flink-operator-helm"
	expect: {
		components: flink: {
			properties: release: name: "flink-operator-flink-operator-helm"
			inputs?: _|_
		}
		application: spec: workflow: steps: [{name: "migrate-pre"}] @contains()
	}
}

"an upgrade from 1.4.0 with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.4.0"
	parameter: chartInstall: false
	expect: {
		components: "flink-migrations"?: _|_
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade from 1.4.0 runs the migrations around the chart, which reads its release from their record": _from1x & test.#AddonRender & {
	expect: {
		components: {
			"flink-migrations": properties: objects: [{
				kind: "ConfigMap"
				data: {
					"detect-1x":             =~"kind: detect"
					"installed-by-1x":       =~"kind: guard"
					"release-managed-by-1x": =~"kind: guard"
					"takeover-1x":           =~"kind: migration"
				} @exact()
			}]
			flink: inputs: [{from: "flink-release", parameterKey: "release.name"}]
		}
		application: spec: workflow: steps: [
			{name: "migrate-record"},
			{name: "migrate-pre", properties: policies: ["deploy-flink-kubernetes-operator", "flink-migrate-pre"]},
			{name: "deploy", properties: policies: ["deploy-flink-kubernetes-operator", "flink-install"]},
			{name: "migrate-post", properties: policies: ["deploy-flink-kubernetes-operator", "flink-migrate-post"]},
			{name: "deploy-hub", properties: policies: ["deploy-hub", "flink-relation"]},
		] @contains()
	}
}

"the deploy step of an upgrade from 1.4.0 applies the CRDs Job and the PodMonitor with the chart": _from1x & test.#AddonRender & {
	parameter: monitoring: true
	expect: application: spec: policies: [{
		name: "flink-install"
		properties: selector: [
			"flink",
			"flink-crds-access",
			=~"^flink-crds-[0-9a-f]{10}$",
			"flink-pod-monitor",
			"flink-migrate",
		] @exact()
	}] @contains()
}

"an upgrade from 1.4.0 keeps its Namespace, which holds the operator": _from1x & test.#AddonRender & {
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "flink-keep-1x"
		properties: rules: [{selector: componentNames: ["flink-operator-ns"], propagation: "orphan"}] @exact()
	}] @contains()
}

"the migrations may read and suspend 1.4.0's HelmRelease alone": _from1x & test.#AddonRender & {
	expect: components: "flink-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [{
			apiGroups: ["helm.toolkit.fluxcd.io"]
			resources: ["helmreleases"]
			resourceNames: ["flink-operator-helm"]
			verbs: ["get", "patch"]
		}] @exact()
	}] @contains()
}

"the migrations read 1.4.0's HelmRelease in the addon's namespace": _from1x & test.#AddonRender & {
	previousParameters: namespace: "streaming"
	parameter: namespace: "streaming"
	expect: application: spec: components: [{
		name: =~"^flink-migrate-pre-"
		properties: cmd: [_, _, _, _, _, _, "1.16.1", _, _, _, _, _, _, "-context", =~#""namespace":"streaming""#, _, _]
	}] @contains()
}

"a migration switched off is passed to the Jobs as off": _from1x & test.#AddonRender & {
	parameter: migration: "takeover-1x": false
	expect: application: spec: components: [{
		name: =~"^flink-migrate-pre-"
		properties: cmd: [_, _, _, _, _, _, _, _, _, _, _, "-params", =~#""takeover-1x":false"#, _, _, _, _]
	}] @contains()
}

"an upgrade from 1.4.0 into another namespace is refused, since the takeover reads 1.4.0's": _from1x & test.#AddonRender & {
	previousParameters: namespace: "flink-operator"
	parameter: namespace: "streaming"
	expect: error: =~"upgrading from flink-kubernetes-operator 1\\.4\\.0, which runs the operator in flink-operator: keep namespace=flink-operator for the upgrade"
}
