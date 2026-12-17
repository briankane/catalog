import "vela/test"

_from030: {
	addon:           ".."
	previousVersion: "0.3.0"
}

"a fresh install runs no migrations, only the port guard": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "node-exporter-migrate-access"?: _|_
		components: "node-exporter-migrations": properties: objects: [{data: "port-check": =~"phase: guard"}]
		application: spec: workflow: steps: [{name: =~"^migrate-"}] @contains() @not()
	}
}

"an upgrade from 0.3.0 ships the detect, the guard and the clear": _from030 & test.#AddonRender & {
	expect: components: "node-exporter-migrations": properties: objects: [{
		kind: "ConfigMap"
		metadata: {name: "node-exporter-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "node-exporter"}
		data: {
			"detect-0x":       =~"kind: detect"
			"installed-by-0x": =~"kind: guard"
			"clear-0x":        =~"kind: migration"
			"port-check":      =~"kind: guard"
		} @exact()
	}]
}

"the migrations may read and delete node-exporter's DaemonSet and Service by name, and nothing else": _from030 & test.#AddonRender & {
	expect: components: "node-exporter-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "node-exporter-migrate"
		rules: [
			{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: ["node-exporter"], verbs: ["get", "delete"]},
			{apiGroups: [""], resources: ["services"], resourceNames: ["node-exporter"], verbs: ["get", "delete"]},
		] @exact()
	}] @contains()
}

"the Jobs run hardened, retrying, on the addon-migrate image, against the pinned chart": _from030 & test.#AddonRender & {
	expect: application: spec: components: [{
		name: =~"^migrate-pre-[0-9a-f]{10}$"
		type: "task"
		properties: {
			image:   "ghcr.io/kubevela/addon-migrate:latest"
			restart: "OnFailure"
			cmd: ["/migrate", "-addon", "node-exporter", "-phase", "pre", "-target", "6.0.1", "-repo", "https://prometheus-community.github.io/helm-charts", "-chart", "prometheus-node-exporter", ...]
		}
		traits: [{type: "service-account", properties: name: "node-exporter-migrate"}, {
			type: "json-patch"
			properties: operations: [
				{path: "/spec/backoffLimit", value: 1000},
				{path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, seccompProfile: type: "RuntimeDefault"}},
				{path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}},
			]
		}]
	}, {name: =~"^migrate-post-"}] @contains()
}

"the Jobs' pods go with them": _from030 & test.#AddonRender & {
	expect: application: spec: policies: [{
		name: "node-exporter-migrate-clean-up"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}] @contains()
}

"migration.image names a mirror's copy of the runner, for the guard too": _from030 & test.#AddonRender & {
	parameter: migration: image: "registry.example.com/addon-migrate:v1"
	expect: application: spec: components: [
		{name: =~"^migrate-pre-", properties: image: "registry.example.com/addon-migrate:v1"},
		{name: =~"^guard-", properties: image: "registry.example.com/addon-migrate:v1"},
	] @contains()
}

"the guard may list DaemonSets and read its entries, and nothing else": test.#AddonRender & {
	addon: ".."
	expect: components: "node-exporter-guard-access": properties: objects: [
		{kind: "ServiceAccount", metadata: {name: "node-exporter-guard", namespace: "vela-system"}},
		{kind: "Role", rules: [{apiGroups: [""], resources: ["configmaps"], resourceNames: ["node-exporter-migrations"], verbs: ["get"]}] @exact()},
		{kind: "RoleBinding"},
		{kind: "ClusterRole", metadata: name: "node-exporter-guard", rules: [{apiGroups: ["apps"], resources: ["daemonsets"], verbs: ["list"]}] @exact()},
		{kind: "ClusterRoleBinding"},
	] @exact()
}

"the guard's Job runs the guard phase, hardened and retrying, and its clean-up removes it and every grant": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [{
			name: =~"^guard-[0-9a-f]{10}$"
			type: "task"
			dependsOn: ["node-exporter-guard-access", "node-exporter-migrations"]
			properties: {
				image:   "ghcr.io/kubevela/addon-migrate:latest"
				restart: "OnFailure"
				cmd: ["/migrate", "-addon", "node-exporter", "-phase", "guard", "-context", =~#""port":9100"#] @exact()
			}
			traits: [{type: "service-account", properties: name: "node-exporter-guard"}, {type: "json-patch", properties: operations: [
				{path: "/spec/backoffLimit", value: 1000},
				{path: "/spec/template/spec/securityContext", value: runAsNonRoot: true},
				{path: "/spec/template/spec/containers/0/securityContext"},
				{path: "/metadata/finalizers", value: ["foregroundDeletion"]},
			]}]
		}] @contains()
		workflow: steps: [{name: "guard-clean-up", properties: objects: [
			{apiVersion: "batch/v1", kind: "Job", name: =~"^addon-node-exporter-guard-[0-9a-f]{10}$", namespace: "vela-system"},
			{kind: "ServiceAccount", name: "node-exporter-guard", namespace: "vela-system"},
			{kind: "Role", name: "node-exporter-guard", namespace: "vela-system"},
			{kind: "RoleBinding", name: "node-exporter-guard", namespace: "vela-system"},
			{kind: "ClusterRole", name: "node-exporter-guard", namespace?: _|_},
			{kind: "ClusterRoleBinding", name: "node-exporter-guard", namespace?: _|_},
		] @exact()}] @contains()
	}
}

"applied once, the guard isn't put back between installs once it is removed": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		type: "apply-once"
		name: "node-exporter-guard-once"
		properties: {enable: true, rules: [{selector: componentNames: ["node-exporter-guard-access", =~"^guard-"], strategy: {path: ["*"], affect: "always"}}] @exact()}
	}] @contains()
}

"chartInstall false on the move from 0.3.0 runs no migrations: GC removes 0.3.0's exporter": _from030 & test.#AddonRender & {
	parameter: chartInstall: false
	expect: components: "node-exporter-migrations"?: _|_
}
