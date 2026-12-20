import ( "vela/test"

	// No earlier version of the addon exists, so no migrations: four guards ahead of the deploy and a check after it.
)

"ships the five checks and nothing that changes the cluster": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "longhorn-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "longhorn-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "longhorn"}
			data: {
				"existing-install":  =~"phase: guard"
				"allow-uninstall":   =~"phase: guard"
				"argo-version":      =~"phase: guard"
				"kept-version":      =~"phase: guard"
				"node-requirements": =~"phase: verify"
			} @exact()
		}]
		application: spec: {
			components: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"the guard may only list DaemonSets and read the kept version by default": test.#AddonRender & {
	addon: ".."
	expect: components: "longhorn-guard-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "longhorn-guard"
			rules: [
				{apiGroups: ["apps"], resources: ["daemonsets"], verbs: ["list"]},
				{apiGroups: ["longhorn.io"], resources: ["settings"], resourceNames: ["current-longhorn-version"], verbs: ["get"]},
			] @exact()
		}] @contains()
	}
}

"the guard may list Longhorn volumes only when allowUninstall is set": test.#AddonRender & {
	addon: ".."
	parameter: allowUninstall: true
	expect: components: "longhorn-guard-access": properties: {
		objects: [{
			kind: "ClusterRole"
			rules: [
				{apiGroups: ["apps"], resources: ["daemonsets"], verbs: ["list"]},
				{apiGroups: ["longhorn.io"], resources: ["settings"], resourceNames: ["current-longhorn-version"], verbs: ["get"]},
				{apiGroups: ["longhorn.io"], resources: ["volumes"], verbs: ["list"]},
			] @exact()
		}] @contains()
	}
}

"the guard may get Argo CD's application controller, by name, only on argo": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: "longhorn-guard-access": properties: {
		objects: [{
			kind: "ClusterRole"
			rules: [
				{apiGroups: ["apps"], resources: ["daemonsets"], verbs: ["list"]},
				{apiGroups: ["longhorn.io"], resources: ["settings"], resourceNames: ["current-longhorn-version"], verbs: ["get"]},
				{apiGroups: ["apps"], resources: ["statefulsets"], resourceNames: ["argocd-application-controller"], verbs: ["get"]},
			] @exact()
		}] @contains()
	}
}

"the check may get the manager DaemonSet by name and list Longhorn's nodes, and nothing else": test.#AddonRender & {
	addon: ".."
	expect: components: "longhorn-verify-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "longhorn-verify"
			rules: [
				{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: ["longhorn-manager"], verbs: ["get"]},
				{apiGroups: ["longhorn.io"], resources: ["nodes"], verbs: ["list"]},
			] @exact()
		}] @contains()
	}
}

"the guard knows the namespace, the installer, the release, allowUninstall, Argo CD's namespace and the version": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", allowUninstall: true, releaseName: "storage", version: "1.12.2"}
	expect: application: spec: {
		components: [{
			name: =~"^guard-[0-9a-f]{10}$"
			type: "task"
			properties: {
				cmd: ["/migrate", "-addon", "longhorn", "-phase", "guard", "-context", =~#""namespace":"longhorn-system""# & =~#""installWith":"argo""# & =~#""release":"storage""# & =~#""allowUninstall":true"# & =~#""argoNamespace":"argocd""# & =~#""version":"1.12.2""#] @exact()
			}
		}] @contains()
	}
}

"the check runs after the deploy, in longhorn-system": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [{
			name: =~"^verify-[0-9a-f]{10}$"
			properties: {
				cmd: ["/migrate", "-addon", "longhorn", "-phase", "verify", "-context", =~#""namespace":"longhorn-system""#] @exact()
			}
		}] @contains()
	}
}

"no checks with chartInstall false": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{name: =~"^(guard|verify)-"}] @contains() @not()
	}
}

"the guard takes over the release longhorn by default": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [{
			name: =~"^guard-[0-9a-f]{10}$"
			properties: cmd: [_, _, _, _, _, _, =~#""release":"longhorn""#]
		}] @contains()
	}
}
