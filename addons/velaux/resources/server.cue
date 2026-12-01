package main

import (
	"list"
	"strings"
)

_version: context.metadata.version

database: *[if param["database"] != _|_ {
	"--datastore-database=" + param["database"]
}] | []

dbURL: *[if param["dbURL"] != _|_ {
	"--datastore-url=" + param["dbURL"]
}] | []

// The flag is always passed, so the addon decides whatever the image's default.
enableImpersonation: [
	if param["enableImpersonation"] {"--feature-gates=EnableImpersonation=true"},
	if !param["enableImpersonation"] {"--feature-gates=EnableImpersonation=false"},
]

enableRollouts: [
	if param["enableRollouts"] {"--feature-gates=EnableRollouts=true"},
]

// The ConfigMaps in vela-system holding this server's group mappings and
// branding, named apart from the other VelaUX addon's.
rbacConfigMap:          "velaux-rbac-cm"
platformRolesConfigMap: "velaux-platform-roles"
brandingConfigMap:      "velaux-configuration"
configMaps: ["--rbac-configmap=" + rbacConfigMap, "--platform-roles-configmap=" + platformRolesConfigMap, "--customisation-configmap=" + brandingConfigMap]

trustedProxies: *[if param["trustedProxies"] != _|_ {
	"--trusted-proxies=" + strings.Join(param["trustedProxies"], ",")
}] | []

// In-cluster callers, a Global Portal and its hubs, reach the server over https on 8443.
tlsSecret: "velaux-server-tls"
// The Global Portal on this cluster reaches the hub over https, so joinLocalPortal serves it.
_serveTLS: param["serviceTLS"] || param["joinLocalPortal"]
tls: *[] | [...string]
if _serveTLS {
	tls: ["--tls-secret=" + tlsSecret, "--tls-hosts=velaux-server.vela-system.svc,velaux-server.vela-system.svc.cluster.local"]
}

keyLife: ["--service-key-lifetime=" + param["serviceKeyLifetime"]]

rateLimits: *[] | [...string]
if param["rateLimits"] != _|_ {
	rateLimits: [
		if param.rateLimits.calls != _|_ {"--rate-limit-calls=\(param.rateLimits.calls)"},
		if param.rateLimits.callBurst != _|_ {"--rate-limit-call-burst=\(param.rateLimits.callBurst)"},
		if param.rateLimits.signIns != _|_ {"--rate-limit-sign-ins=\(param.rateLimits.signIns)"},
		if param.rateLimits.signInBurst != _|_ {"--rate-limit-sign-in-burst=\(param.rateLimits.signInBurst)"},
		if param.rateLimits.sourceSignIns != _|_ {"--rate-limit-source-sign-ins=\(param.rateLimits.sourceSignIns)"},
		if param.rateLimits.sourceSignInBurst != _|_ {"--rate-limit-source-sign-in-burst=\(param.rateLimits.sourceSignInBurst)"},
	]
}

// A hub joins its portal at start; the token stays out of the command line.
join: *[] | [...string]
if param["joinLocalPortal"] {
	join: [
		"--portal-url=https://velaux-portal-server.vela-system.svc:8443",
		"--hub-name=" + param["localHubName"],
		"--hub-url=https://velaux-server.vela-system.svc:8443",
		"--portal-join-token-file=" + _localJoin.mountPath + "/token",
		"--portal-ca-bundle-file=" + _localPortalCA.mountPath + "/ca.crt",
	]
}

// The Global Portal on this cluster writes the join token, and its serving
// Secret holds the CA its certificate is checked against.
_localJoin: {name: "portal-join", mountPath: "/etc/velaux/portal-join", secretName: "velaux-local-hub-join"}
_localPortalCA: {name: "portal-ca", mountPath: "/etc/velaux/portal-ca", secretName: "velaux-portal-server-tls", items: [{key: "ca.crt", path: "ca.crt"}]}
if param["portal"] != _|_ {
	join: list.Concat([[
		"--portal-url=" + param.portal.url,
		"--hub-name=" + param.portal.hubName,
		"--hub-url=" + param.portal.hubURL,
	], [
		if param.portal.hubAlias != _|_ {"--hub-alias=" + param.portal.hubAlias},
		if param.portal.hubLabels != _|_ {"--hub-labels=" + strings.Join([for k, v in param.portal.hubLabels {k + "=" + v}], ",")},
		if param.portal.keyAllowedFrom != _|_ {"--hub-key-allowed-from=" + strings.Join(param.portal.keyAllowedFrom, ",")},
		if param.portal.hubCABundle != _|_ {"--hub-ca-bundle=" + param.portal.hubCABundle},
	]])
}

_nginxTrait: *[
	if param["domain"] != _|_ && param["gatewayDriver"] == "nginx" {
		{
			type: "gateway"
			properties: {
				domain: param["domain"]
				http: {
					"/": 8000
				}
				class: "nginx"
				if param["secretName"] != _|_ {
					secretName: param["secretName"]
				}
			}
		}
	},
] | []

_traefikTrait: *[
	if param["domain"] != _|_ && param["gatewayDriver"] == "traefik" {
		{
			type: "http-route"
			properties: {
				domains: [param["domain"]]
				rules: [{port: 8000}]
			}
		}
	},
] | []

_httpsTrait: *[if param["secretName"] != _|_ && param["domain"] != _|_ && param["gatewayDriver"] == "traefik" {
	type: "https-route"
	properties: {
		domains: [param["domain"]]
		rules: [{port: 8000}]
		secrets: [{
			name: param["secretName"]
		}]
	}}] | []

server: {
	name: "velaux-server"
	type: "webservice"
	properties: {
		if param["repo"] == _|_ {
			image: "oamdev/velaux:" + _version
		}

		if param["repo"] != _|_ {
			image: param["repo"] + "/" + "oamdev/velaux:" + _version
		}

		if param["imagePullSecrets"] != _|_ {
			imagePullSecrets: param["imagePullSecrets"]
		}

		if param["serviceType"] != _|_ {
			exposeType: param["serviceType"]
		}

		cmd: list.Concat([["server", "--datastore-type=" + param["dbType"], "--feature-gates=EnableCacheJSFile=true"], tls, database, dbURL, enableImpersonation, enableRollouts, trustedProxies, keyLife, rateLimits, join, signIn, tokenIntegrationsFlag, configMaps])
		if param["portal"] != _|_ {
			env: [{
				name: "VELAUX_PORTAL_JOIN_TOKEN"
				valueFrom: secretKeyRef: {
					name: param.portal.joinTokenSecret
					key:  "token"
				}
			}, if param.portal.portalCASecret != _|_ {
				name: "VELAUX_PORTAL_CA_BUNDLE"
				valueFrom: secretKeyRef: {
					name: param.portal.portalCASecret
					key:  "ca.crt"
				}
			}]
		}
		if param["joinLocalPortal"] {
			volumeMounts: secret: [_localJoin, _localPortalCA]
		}
		ports: [
			{
				port:     8000
				protocol: "TCP"
				expose:   true
				if param["serviceType"] == "NodePort" {
					nodePort: param["nodePort"]
				}
			},
			if _serveTLS {
				port:     8443
				protocol: "TCP"
				expose:   true
			},
		]
		// Ready once it serves: hubs and the portal reach each other over HTTPS.
		readinessProbe: {
			tcpSocket: port: *8000 | int
			if _serveTLS {
				tcpSocket: port: 8443
			}
			periodSeconds: 3
		}
	}
	dependsOn: ["velaux-additional-privileges"]
	traits: list.Concat([[
		{
			type: "service-account"
			properties: name: param["serviceAccountName"]
		},
		{type: "scaler", properties: replicas: param["replicas"]},
	], _nginxTrait, _traefikTrait, _httpsTrait])
}
