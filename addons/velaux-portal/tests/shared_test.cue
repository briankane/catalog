import "vela/test"

// The names the Global Portal gives the parts it shares with the other VelaUX addon.
_server:            "velaux-portal-server"
_privileges:        "velaux-portal-additional-privileges"
_signInGroups:      "velaux-portal-sign-in-groups"
_storeNamespace:    "velaux-portal"
_storeRole:         "kubevela:ux:portal-store"
_sa:                "kubevela-ux-portal"
_nodePort:          30001
_rbacConfigMap:     "velaux-portal-rbac-cm"
_platformRoles: "velaux-portal-platform-roles"
_tlsSecret:         "velaux-portal-server-tls"
_storeNamespaceComponent: "velaux-portal-store-namespace"
_tokenIntegrations: "velaux-portal-token-integrations"
_brandingConfigMap: "velaux-portal-configuration"

// The rest of this file is the same in addons/velaux/tests and
// addons/velaux-portal/tests: it pins what the two addons share, so a change to
// one addon's copy fails here until the other's matches.

"maps the shared parameters to the server's flags": test.#AddonRender & {
	addon: ".."
	parameter: {
		dbType: "mongodb"
		dbURL:  "mongodb://db.example.com:27017"
		trustedProxies: ["10.0.0.0/8", "192.168.0.0/16"]
		serviceKeyLifetime: "720h"
		enableRollouts:     true
		rateLimits: {calls: 20, callBurst: 40, signIns: 1, signInBurst: 5, sourceSignIns: 2, sourceSignInBurst: 10}
		sso:                  true
		disablePasswordLogin: true
		publicURL:            "https://ux.example.com"
		initAdminSecret:      "first-admin"
	}
	expect: components: (_server): properties: {
		cmd: [
			"server",
			"--datastore-type=mongodb",
			"--datastore-url=mongodb://db.example.com:27017",
			"--feature-gates=EnableRollouts=true",
			"--trusted-proxies=10.0.0.0/8,192.168.0.0/16",
			"--service-key-lifetime=720h",
			"--rate-limit-calls=20",
			"--rate-limit-call-burst=40",
			"--rate-limit-sign-ins=1",
			"--rate-limit-sign-in-burst=5",
			"--rate-limit-source-sign-ins=2",
			"--rate-limit-source-sign-in-burst=10",
			"--sso=true",
			"--disable-password-login=true",
			"--public-url=https://ux.example.com",
			"--init-admin-secret=vela-system/first-admin",
			"--rbac-configmap=" + _rbacConfigMap,
			"--customisation-configmap=" + _brandingConfigMap,
		] @contains()
	}
}

"keys live 90 days unless set": test.#AddonRender & {
	addon: ".."
	expect: components: (_server): properties: {
		cmd: ["--service-key-lifetime=2160h"] @contains()
	}
}

"platform roles for sign-in groups go to the addon's own ConfigMap": test.#AddonRender & {
	addon: ".."
	parameter: platformRoles: {"platform-team": ["admin"]}
	expect: components: (_signInGroups): {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {name: _platformRoles, namespace: "vela-system"}
			data: platformRoles: "platform-team:\n  - admin\n"
		}]
	}
}

"without platform roles the ConfigMap stays, emptied, so the UI's group mappings are never touched": test.#AddonRender & {
	addon: ".."
	expect: components: (_signInGroups): properties: objects: [{
		metadata: name: _platformRoles
		data: platformRoles: "{}\n"
	}]
	expect: components: (_server): properties: {
		cmd: ["--rbac-configmap=" + _rbacConfigMap, "--platform-roles-configmap=" + _platformRoles] @contains()
	}
}

"the kubeapi datastore gets a Role over its ConfigMaps": test.#AddonRender & {
	addon: ".."
	expect: components: (_privileges): properties: {
		objects: [
			{
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: _storeRole, namespace: _storeNamespace}
				rules: [{
					apiGroups: [""]
					resources: ["configmaps"]
					verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
				}] @contains()
			},
			{
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: _storeRole, namespace: _storeNamespace}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: _storeRole}
				subjects: [{kind: "ServiceAccount", name: _sa, namespace: "vela-system"}]
			},
		] @contains()
	}
}

"the ServiceAccount and its token Secret": test.#AddonRender & {
	addon: ".."
	expect: components: (_privileges): properties: {
		objects: [
			{apiVersion: "v1", kind: "ServiceAccount", metadata: {name: _sa, namespace: "vela-system"}, secrets: [{name: _sa + "-token"}]},
			{
				apiVersion: "v1"
				kind:       "Secret"
				metadata: {name: _sa + "-token", namespace: "vela-system", annotations: "kubernetes.io/service-account.name": _sa}
				type: "kubernetes.io/service-account-token"
			},
		] @contains()
	}
}

"runs as its ServiceAccount, scaled to the replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: (_server): {
		type: "webservice"
		dependsOn: [_privileges]
		traits: [
			{type: "service-account", properties: name: _sa},
			{type: "scaler", properties: replicas: 3},
		] @contains()
	}
}

"a NodePort service on the default port": test.#AddonRender & {
	addon: ".."
	parameter: serviceType: "NodePort"
	expect: components: (_server): properties: {
		exposeType: "NodePort"
		ports: [{port: 8000, protocol: "TCP", expose: true, nodePort: _nodePort}]
	}
}

"the image from a mirror, with pull secrets": test.#AddonRender & {
	addon: ".."
	parameter: {repo: "registry.example.com", imagePullSecrets: ["mirror-pull"]}
	expect: components: (_server): properties: {
		image: =~"^registry.example.com/oamdev/velaux:"
		imagePullSecrets: ["mirror-pull"]
	}
}

"a domain through nginx": test.#AddonRender & {
	addon: ".."
	parameter: domain: "ux.example.com"
	expect: components: (_server): {
		traits: [{type: "gateway", properties: {domain: "ux.example.com", http: "/": 8000, class: "nginx"}}] @contains()
	}
}

"a domain through traefik, with TLS": test.#AddonRender & {
	addon: ".."
	parameter: {domain: "ux.example.com", gatewayDriver: "traefik", secretName: "ux-tls"}
	expect: components: (_server): {
		traits: [
			{type: "http-route", properties: {domains: ["ux.example.com"], rules: [{port: 8000}]}},
			{type: "https-route", properties: {domains: ["ux.example.com"], rules: [{port: 8000}], secrets: [{name: "ux-tls"}]}},
		] @contains()
	}
}

"serves https on 8443 beside http, from its own Secret": test.#AddonRender & {
	addon: ".."
	parameter: serviceTLS: true
	expect: components: (_server): properties: {
		cmd: ["--tls-secret=" + _tlsSecret, "--tls-hosts=" + _server + ".vela-system.svc," + _server + ".vela-system.svc.cluster.local"] @contains()
		ports: [{port: 8000, protocol: "TCP", expose: true}, {port: 8443, protocol: "TCP", expose: true}]
	}
}

"serves plain http only unless asked": test.#AddonRender & {
	addon: ".."
	expect: components: (_server): properties: ports: [{port: 8000, protocol: "TCP", expose: true}]
}

"makes the datastore namespace before the grants in it": test.#AddonRender & {
	addon: ".."
	expect: components: {
		(_storeNamespaceComponent): {
			type: "k8s-objects"
			properties: objects: [{apiVersion: "v1", kind: "Namespace", metadata: name: _storeNamespace}]
		}
		(_privileges): dependsOn: [_storeNamespaceComponent]
	}
}

"Dex at another address, with its config in another Secret": test.#AddonRender & {
	addon: ".."
	parameter: {dexServer: "http://sso-dex.identity:5556", dexConfigSecret: "sso-dex"}
	expect: components: (_server): properties: cmd: ["--dex-server=http://sso-dex.identity:5556", "--dex-config-secret=sso-dex"] @contains()
}

"declares token integrations, applied by the server from a ConfigMap": test.#AddonRender & {
	addon: ".."
	parameter: tokenIntegrations: [{
		name:     "ci"
		type:     "github"
		issuer:   "https://token.actions.githubusercontent.com"
		audience: "velaux"
		rules: [{claims: [{claim: "repository", value: "acme/platform"}], account: "ci-bot", permissions: ["applications-read"]}]
	}]
	expect: components: {
		(_server): properties: cmd: ["--token-integrations-configmap=" + _tokenIntegrations] @contains()
		(_tokenIntegrations): {
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "v1"
				kind:       "ConfigMap"
				metadata: {name: _tokenIntegrations, namespace: "vela-system"}
				data: integrations: "- name: ci\n  type: github\n  issuer: https://token.actions.githubusercontent.com\n  audience: velaux\n  rules:\n    - claims:\n        - claim: repository\n          op: equals\n          value: acme/platform\n      account: ci-bot\n      permissions:\n        - applications-read\n"
			}]
		}
	}
}

"an empty list of token integrations, so dropping them removes them": test.#AddonRender & {
	addon: ".."
	expect: components: (_tokenIntegrations): properties: objects: [{data: integrations: "[]\n"}]
}

"the nginx gateway serves TLS from secretName": test.#AddonRender & {
	addon: ".."
	parameter: {domain: "ux.example.com", secretName: "ux-tls"}
	expect: components: (_server): traits: [{type: "gateway", properties: {class: "nginx", secretName: "ux-tls"}}] @contains()
}

"an empty string reads as unset, as in the Helm chart": test.#AddonRender & {
	addon: ".."
	parameter: {database: "", dexConfigSecret: "", dexServer: "", publicURL: "", initAdminSecret: ""}
	expect: components: (_storeNamespaceComponent): properties: objects: [{metadata: name: _storeNamespace}]
}
