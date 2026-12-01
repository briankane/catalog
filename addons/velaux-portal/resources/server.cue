package main

import (
	"list"
	"strconv"
	"strings"
)

_version: context.metadata.version

database: ["--datastore-database=" + _storeNamespace]

dbURL: *[if param["dbURL"] != _|_ {
	"--datastore-url=" + param["dbURL"]
}] | []

enableRollouts: [
	if param["enableRollouts"] {"--feature-gates=EnableRollouts=true"},
]

// In-cluster callers, a Global Portal and its hubs, reach the server over https on 8443.
tlsSecret: "velaux-portal-server-tls"
// A hub on this cluster reaches the portal over https, so localHub serves it.
_serveTLS: param["serviceTLS"] || param["localHub"]
tls: *[] | [...string]
if _serveTLS {
	tls: ["--tls-secret=" + tlsSecret, "--tls-hosts=velaux-portal-server.vela-system.svc,velaux-portal-server.vela-system.svc.cluster.local"]
}

mode: ["--mode=portal"]

// The Secret the portal keeps a join token in for a hub on this cluster.
localHubTokenSecret: "velaux-local-hub-join"
localHub: *[] | [...string]
if param["localHub"] {
	localHub: ["--local-hub=" + param["localHubName"], "--local-hub-token-secret=" + localHubTokenSecret]
}

// The ConfigMaps in vela-system holding this server's group mappings and
// branding, named apart from the other VelaUX addon's.
rbacConfigMap:          "velaux-portal-rbac-cm"
platformRolesConfigMap: "velaux-portal-platform-roles"
brandingConfigMap:      "velaux-portal-configuration"
configMaps: ["--rbac-configmap=" + rbacConfigMap, "--platform-roles-configmap=" + platformRolesConfigMap, "--customisation-configmap=" + brandingConfigMap]

trustedProxies: *[if param["trustedProxies"] != _|_ {
	"--trusted-proxies=" + strings.Join(param["trustedProxies"], ",")
}] | []

keyLife: [
	"--service-key-lifetime=" + param["serviceKeyLifetime"],
	if param["hubKeyRenewAt"] != _|_ {"--hub-key-renew-at=" + strconv.FormatInt(param["hubKeyRenewAt"], 10)},
]

allHubsCache: *[] | [...string]
if param["allHubsCacheSize"] != _|_ {
	allHubsCache: ["--all-hubs-cache-size=" + strconv.FormatInt(param["allHubsCacheSize"], 10)]
}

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
	name: "velaux-portal-server"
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

		cmd: list.Concat([["server", "--datastore-type=" + param["dbType"], "--feature-gates=EnableCacheJSFile=true"], tls, localHub, database, dbURL, enableRollouts, mode, trustedProxies, keyLife, allHubsCache, rateLimits, signIn, tokenIntegrationsFlag, configMaps])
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
	dependsOn: ["velaux-portal-additional-privileges"]
	traits: list.Concat([[
		{
			type: "service-account"
			properties: name: param["serviceAccountName"]
		},
		{type: "scaler", properties: replicas: param["replicas"]},
	], _nginxTrait, _traefikTrait, _httpsTrait])
}
