import "vela/test"

"may make and renew only its serving Secret": test.#AddonRender & {
	addon: ".."
	parameter: serviceTLS: true
	expect: components: "velaux-additional-privileges": properties: objects: [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: "kubevela:ux:server", namespace: "vela-system"}
		rules: [
			{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
			{apiGroups: [""], resources: ["secrets"], resourceNames: ["velaux-server-tls"], verbs: ["get", "update"]},
		] @contains()
	}] @contains()
}

"trusts a portal on this cluster through its serving Secret's CA": test.#AddonRender & {
	addon: ".."
	parameter: portal: {
		url:             "https://velaux-portal-server.vela-system.svc:8443"
		hubName:         "local"
		hubURL:          "https://velaux-server.vela-system.svc:8443"
		joinTokenSecret: "portal-join"
		portalCASecret:  "velaux-portal-server-tls"
	}
	expect: components: "velaux-server": properties: env: [
		{name: "VELAUX_PORTAL_JOIN_TOKEN", valueFrom: secretKeyRef: {name: "portal-join", key: "token"}},
		{name: "VELAUX_PORTAL_CA_BUNDLE", valueFrom: secretKeyRef: {name: "velaux-portal-server-tls", key: "ca.crt"}},
	]
}

"joins the Global Portal on this cluster with what it writes": test.#AddonRender & {
	addon: ".."
	parameter: joinLocalPortal: true
	expect: components: "velaux-server": properties: {
		cmd: [
			"--tls-secret=velaux-server-tls",
			"--portal-url=https://velaux-portal-server.vela-system.svc:8443",
			"--hub-name=local",
			"--hub-url=https://velaux-server.vela-system.svc:8443",
			"--portal-join-token-secret=velaux-local-hub-join",
			"--portal-ca-secret=velaux-portal-server-tls",
		] @contains()
		ports: [{port: 8000, protocol: "TCP", expose: true}, {port: 8443, protocol: "TCP", expose: true}]
	}
}

"reads the portal's Secrets through the API, so it starts before the portal": test.#AddonRender & {
	addon: ".."
	parameter: joinLocalPortal: true
	expect: components: "velaux-additional-privileges": properties: objects: [
		{
			kind: "Role"
			metadata: name: "kubevela:ux:server"
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: ["velaux-local-hub-join", "velaux-portal-server-tls"], verbs: ["get"]},
			] @contains()
		},
	] @contains()
}

"the ServiceAccount and its token Secret": test.#AddonRender & {
	addon: ".."
	expect: components: "velaux-additional-privileges": properties: objects: [
		{apiVersion: "v1", kind: "ServiceAccount", metadata: {name: "kubevela-ux", namespace: "vela-system"}, secrets: [{name: "kubevela-ux-token"}]},
		{
			apiVersion: "v1"
			kind:       "Secret"
			metadata: {name: "kubevela-ux-token", namespace: "vela-system", annotations: "kubernetes.io/service-account.name": "kubevela-ux"}
			type: "kubernetes.io/service-account-token"
		},
	] @contains()
}
