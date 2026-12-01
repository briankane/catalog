package main

import (
	"list"
	"strconv"
	"strings"
)

_version: context.metadata.version

database: ["--datastore-database=" + _storeNamespace]

dbURL: *[if parameter["dbURL"] != _|_ {
	"--datastore-url=" + parameter["dbURL"]
}] | []

enableRollouts: [
	if parameter["enableRollouts"] {"--feature-gates=EnableRollouts=true"},
]

// In-cluster callers, a Global Portal and its hubs, reach the server over https on 8443.
tlsSecret: "velaux-portal-server-tls"
// A hub on this cluster reaches the portal over https, so localHub serves it.
_serveTLS: parameter["serviceTLS"] || parameter["localHub"]
tls: *[] | [...string]
if _serveTLS {
	tls: ["--tls-secret=" + tlsSecret, "--tls-hosts=velaux-portal-server.vela-system.svc,velaux-portal-server.vela-system.svc.cluster.local"]
}

mode: ["--mode=portal"]

// The Secret the portal keeps a join token in for a hub on this cluster.
localHubTokenSecret: "velaux-local-hub-join"
localHub: *[] | [...string]
if parameter["localHub"] {
	localHub: ["--local-hub=" + parameter["localHubName"], "--local-hub-token-secret=" + localHubTokenSecret]
}

// The ConfigMaps in vela-system holding this server's group mappings and
// branding, named apart from the other VelaUX addon's.
rbacConfigMap:     "velaux-portal-rbac-cm"
platformRolesConfigMap: "velaux-portal-platform-roles"
brandingConfigMap: "velaux-portal-configuration"
configMaps: ["--rbac-configmap=" + rbacConfigMap, "--platform-roles-configmap=" + platformRolesConfigMap, "--customisation-configmap=" + brandingConfigMap]

trustedProxies: *[if parameter["trustedProxies"] != _|_ {
	"--trusted-proxies=" + strings.Join(parameter["trustedProxies"], ",")
}] | []

keyLife: [
	"--service-key-lifetime=" + parameter["serviceKeyLifetime"],
	if parameter["hubKeyRenewAt"] != _|_ {"--hub-key-renew-at=" + strconv.FormatInt(parameter["hubKeyRenewAt"], 10)},
]

allHubsCache: *[] | [...string]
if parameter["allHubsCacheSize"] != _|_ {
	allHubsCache: ["--all-hubs-cache-size=" + strconv.FormatInt(parameter["allHubsCacheSize"], 10)]
}

rateLimits: *[] | [...string]
if parameter["rateLimits"] != _|_ {
	rateLimits: [
		if parameter.rateLimits.calls != _|_ {"--rate-limit-calls=\(parameter.rateLimits.calls)"},
		if parameter.rateLimits.callBurst != _|_ {"--rate-limit-call-burst=\(parameter.rateLimits.callBurst)"},
		if parameter.rateLimits.signIns != _|_ {"--rate-limit-sign-ins=\(parameter.rateLimits.signIns)"},
		if parameter.rateLimits.signInBurst != _|_ {"--rate-limit-sign-in-burst=\(parameter.rateLimits.signInBurst)"},
		if parameter.rateLimits.sourceSignIns != _|_ {"--rate-limit-source-sign-ins=\(parameter.rateLimits.sourceSignIns)"},
		if parameter.rateLimits.sourceSignInBurst != _|_ {"--rate-limit-source-sign-in-burst=\(parameter.rateLimits.sourceSignInBurst)"},
	]
}

_nginxTrait: *[
	if parameter["domain"] != _|_ && parameter["gatewayDriver"] == "nginx" {
		{
			type: "gateway"
			properties: {
				domain: parameter["domain"]
				http: {
					"/": 8000
				}
				class: "nginx"
			}
		}
	},
] | []

_traefikTrait: *[
	if parameter["domain"] != _|_ && parameter["gatewayDriver"] == "traefik" {
		{
			type: "http-route"
			properties: {
				domains: [parameter["domain"]]
				rules: [{port: 8000}]
			}
		}
	},
] | []

_httpsTrait: *[if parameter["secretName"] != _|_ && parameter["domain"] != _|_ && parameter["gatewayDriver"] == "traefik" {
	type: "https-route"
	properties: {
		domains: [parameter["domain"]]
		rules: [{port: 8000}]
		secrets: [{
			name: parameter["secretName"]
		}]
	}}] | []

server: {
	name: "velaux-portal-server"
	type: "webservice"
	properties: {
		if parameter["repo"] == _|_ {
			image: "oamdev/velaux:" + _version
		}

		if parameter["repo"] != _|_ {
			image: parameter["repo"] + "/" + "oamdev/velaux:" + _version
		}

		if parameter["imagePullSecrets"] != _|_ {
			imagePullSecrets: parameter["imagePullSecrets"]
		}

		if parameter["serviceType"] != _|_ {
			exposeType: parameter["serviceType"]
		}

		cmd: list.Concat([["server", "--datastore-type=" + parameter["dbType"], "--feature-gates=EnableCacheJSFile=true"], tls, localHub, database, dbURL, enableRollouts, mode, trustedProxies, keyLife, allHubsCache, rateLimits, signIn, tokenIntegrationsFlag, configMaps])
		ports: [
			{
				port:     8000
				protocol: "TCP"
				expose:   true
				if parameter["serviceType"] == "NodePort" {
					nodePort: parameter["nodePort"]
				}
			},
			if _serveTLS {
				port:     8443
				protocol: "TCP"
				expose:   true
			},
		]
	}
	dependsOn: ["velaux-portal-additional-privileges"]
	traits: list.Concat([[
		{
			type: "service-account"
			properties: name: parameter["serviceAccountName"]
		},
		{type: "scaler", properties: replicas: parameter["replicas"]},
	], _nginxTrait, _traefikTrait, _httpsTrait])
}
