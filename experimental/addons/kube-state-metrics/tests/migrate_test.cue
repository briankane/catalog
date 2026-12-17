import "vela/test"

_from031: {
	addon:           ".."
	previousVersion: "0.3.1"
}

"a fresh install runs no migrations": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "kube-state-metrics-migrations"?: _|_
		components: "kube-state-metrics-migrate-access"?: _|_
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade from 0.3.1 ships the detect, the guard and the clear": _from031 & test.#AddonRender & {
	expect: components: "kube-state-metrics-migrations": properties: objects: [{
		kind: "ConfigMap"
		metadata: {name: "kube-state-metrics-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "kube-state-metrics"}
		data: {
			"detect-0x":       =~"kind: detect"
			"installed-by-0x": =~"kind: guard"
			"clear-0x":        =~"kind: migration"
		} @exact()
	}]
}

"the migrations may read and delete kube-state-metrics' Deployment, Service and ServiceAccount by name, and nothing else": _from031 & test.#AddonRender & {
	expect: components: "kube-state-metrics-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "kube-state-metrics-migrate"
		rules: [
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["kube-state-metrics"], verbs: ["get", "delete"]},
			{apiGroups: [""], resources: ["services", "serviceaccounts"], resourceNames: ["kube-state-metrics"], verbs: ["get", "delete"]},
		] @exact()
	}] @contains()
}

// KubeVela names the Job addon-kube-state-metrics-<component>, and its pods carry that as a label of 63 bytes at most.
"the Jobs run hardened, retrying, on the addon-migrate image, against the pinned chart, under a name that fits a label": _from031 & test.#AddonRender & {
	expect: application: spec: components: [{
		name: =~"^migrate-pre-[0-9a-f]{10}$"
		type: "task"
		properties: {
			image:   "ghcr.io/kubevela/addon-migrate:latest"
			restart: "OnFailure"
			cmd: ["/migrate", "-addon", "kube-state-metrics", "-phase", "pre", "-target", "9.2.0", "-repo", "https://prometheus-community.github.io/helm-charts", "-chart", "kube-state-metrics", ...]
		}
		traits: [{type: "service-account", properties: name: "kube-state-metrics-migrate"}, {
			type: "json-patch"
			properties: operations: [
				{path: "/spec/backoffLimit", value: 1000},
				{path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, seccompProfile: type: "RuntimeDefault"}},
				{path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}},
			]
		}]
	}, {name: =~"^migrate-post-"}] @contains()
}

"the Jobs' pods go with them": _from031 & test.#AddonRender & {
	expect: application: spec: policies: [{
		name: "kube-state-metrics-migrate-clean-up"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}] @contains()
}

"migration.image names a mirror's copy of the runner": _from031 & test.#AddonRender & {
	parameter: migration: image: "registry.example.com/addon-migrate:v1"
	expect: application: spec: components: [{name: =~"^migrate-pre-", properties: image: "registry.example.com/addon-migrate:v1"}] @contains()
}

"chartInstall false on the move from 0.3.1 runs no migrations: GC removes 0.3.1's kube-state-metrics": _from031 & test.#AddonRender & {
	parameter: chartInstall: false
	expect: components: "kube-state-metrics-migrations"?: _|_
}
