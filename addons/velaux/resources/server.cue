package main

import (
	"list"
	"strconv"
	"strings"
)

_version: context.metadata.version

database: *[if parameter["database"] != _|_ {
	"--datastore-database=" + parameter["database"]
}] | []

dbURL: *[if parameter["dbURL"] != _|_ {
	"--datastore-url=" + parameter["dbURL"]
}] | []

// The flag is always passed, so the addon decides whatever the image's default.
enableImpersonation: [
	if parameter["enableImpersonation"] {"--feature-gates=EnableImpersonation=true"},
	if !parameter["enableImpersonation"] {"--feature-gates=EnableImpersonation=false"},
]

enableRollouts: [
	if parameter["enableRollouts"] {"--feature-gates=EnableRollouts=true"},
]

mode: ["--mode=" + parameter["mode"]]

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

// A hub joins its portal at start; the token stays out of the command line.
join: *[] | [...string]
if parameter["portal"] != _|_ {
	join: list.Concat([[
		"--portal-url=" + parameter.portal.url,
		"--hub-name=" + parameter.portal.hubName,
		"--hub-url=" + parameter.portal.hubURL,
	], [
		if parameter.portal.hubAlias != _|_ {"--hub-alias=" + parameter.portal.hubAlias},
		if parameter.portal.hubLabels != _|_ {"--hub-labels=" + strings.Join([for k, v in parameter.portal.hubLabels {k + "=" + v}], ",")},
		if parameter.portal.keyAllowedFrom != _|_ {"--hub-key-allowed-from=" + strings.Join(parameter.portal.keyAllowedFrom, ",")},
		if parameter.portal.hubCABundle != _|_ {"--hub-ca-bundle=" + parameter.portal.hubCABundle},
	]])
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
	name: "velaux-server"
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

		cmd: list.Concat([["server", "--datastore-type=" + parameter["dbType"], "--feature-gates=EnableCacheJSFile=true"], database, dbURL, enableImpersonation, enableRollouts, mode, trustedProxies, keyLife, allHubsCache, rateLimits, join, signIn])
		if parameter["portal"] != _|_ {
			env: [{
				name: "VELAUX_PORTAL_JOIN_TOKEN"
				valueFrom: secretKeyRef: {
					name: parameter.portal.joinTokenSecret
					key:  "token"
				}
			}]
		}
		ports: [
			{
				port:     8000
				protocol: "TCP"
				expose:   true
				if parameter["serviceType"] == "NodePort" {
					nodePort: parameter["nodePort"]
				}
			},
		]
	}
	dependsOn: ["velaux-additional-privileges"]
	traits: list.Concat([[
		{
			type: "service-account"
			properties: name: parameter["serviceAccountName"]
		},
		{type: "scaler", properties: replicas: parameter["replicas"]},
	], _nginxTrait, _traefikTrait, _httpsTrait])
}
