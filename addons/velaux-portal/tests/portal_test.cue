import "vela/test"

"the portal keeps its own branding": test.#AddonRender & {
	addon: ".."
	expect: components: "velaux-portal-additional-privileges": properties: {
		objects: [{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: "kubevela:ux:portal", namespace: "vela-system"}
			rules: [
				{apiGroups: [""], resources: ["configmaps"], resourceNames: ["velaux-portal-configuration"], verbs: ["update"]},
			] @contains()
		}] @contains()
	}
}

#PortalRules: {
	secrets: [...string]
	out: [
		{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "list", "watch"]},
		{apiGroups: [""], resources: ["configmaps"], resourceNames: ["velaux-portal-configuration"], verbs: ["update"]},
		{apiGroups: [""], resources: ["secrets"], resourceNames: secrets, verbs: ["get", "update"]},
		{apiGroups: ["coordination.k8s.io"], resources: ["leases"], resourceNames: ["apiserver-lock-release-watches"], verbs: ["get", "update"]},
	]
}

"reads only the Secrets in vela-system it names": test.#AddonRender & {
	addon: ".."
	expect: components: "velaux-portal-additional-privileges": properties: objects: [{
		kind: "Role"
		metadata: {name: "kubevela:ux:portal", namespace: "vela-system"}
		rules: (#PortalRules & {secrets: ["velaux-portal-dex-config"]}).out
	}] @contains()
}

"names its serving, join token and first admin Secrets when it has them": test.#AddonRender & {
	addon: ".."
	parameter: {localHub: true, initAdminSecret: "portal-admin"}
	expect: components: "velaux-portal-additional-privileges": properties: objects: [{
		kind: "Role"
		metadata: {name: "kubevela:ux:portal", namespace: "vela-system"}
		rules: (#PortalRules & {secrets: ["velaux-portal-dex-config", "velaux-portal-server-tls", "velaux-local-hub-join", "portal-admin"]}).out
	}] @contains()
}

"names the Dex Secret it is given": test.#AddonRender & {
	addon: ".."
	parameter: dexConfigSecret: "sso-dex"
	expect: components: "velaux-portal-additional-privileges": properties: objects: [{
		kind: "Role"
		metadata: {name: "kubevela:ux:portal", namespace: "vela-system"}
		rules: (#PortalRules & {secrets: ["sso-dex"]}).out
	}] @contains()
}

"an empty Dex Secret name is the default one": test.#AddonRender & {
	addon: ".."
	parameter: {dexConfigSecret: "", initAdminSecret: ""}
	expect: components: "velaux-portal-additional-privileges": properties: objects: [{
		kind: "Role"
		metadata: {name: "kubevela:ux:portal", namespace: "vela-system"}
		rules: (#PortalRules & {secrets: ["velaux-portal-dex-config"]}).out
	}] @contains()
}

"refuses vela-system as its datastore": test.#AddonRender & {
	addon: ".."
	parameter: database: "vela-system"
	expect: error: =~"database"
}

"makes what it writes in vela-system empty, since it may create nothing there": test.#AddonRender & {
	addon: ".."
	parameter: {localHub: true}
	expect: components: "velaux-portal-made": properties: objects: [
		{kind: "Secret", type: "Opaque", metadata: name: "velaux-portal-dex-config"},
		{kind: "Secret", type: "Opaque", metadata: name: "velaux-portal-server-tls"},
		{kind: "Secret", type: "Opaque", metadata: name: "velaux-local-hub-join"},
		{kind: "ConfigMap", metadata: name: "velaux-portal-configuration"},
		{kind: "Lease", metadata: name: "apiserver-lock-release-watches"},
	]
	expect: components: "velaux-portal-server": properties: cmd: ["--dex-config-secret=velaux-portal-dex-config"] @contains()
}
