import "vela/test"

// The multi-hub parameters, from the velaux-narrow-role branch's shared, tls and store tests. The chart renders the
// objects those cases checked, and VelaUX's chart tests check them there; here each parameter reaches its value.

_a: addon: ".."

"maps the shared parameters to the chart's values": test.#AddonRender & _a & {
	parameter: {
		dbType: "mongodb"
		dbURLSecret: name: "velaux-db"
		trustedProxies: ["10.0.0.0/8", "192.168.0.0/16"]
		serviceKeyLifetime:   "720h"
		enableRollouts:       true
		rateLimits: {calls: 20, callBurst: 40, signIns: 1, signInBurst: 5, sourceSignIns: 2, sourceSignInBurst: 10}
		sso:                  true
		disablePasswordLogin: true
		publicURL:            "https://ux.example.com"
		initAdminSecret:      "first-admin"
	}
	expect: components: velaux: properties: values: {
		trustedProxies: ["10.0.0.0/8", "192.168.0.0/16"] @exact()
		serviceKeyLifetime:   "720h"
		enableRollouts:       true
		rateLimits: {calls: 20, callBurst: 40, signIns: 1, signInBurst: 5, sourceSignIns: 2, sourceSignInBurst: 10} @exact()
		sso:                  true
		disablePasswordLogin: true
		publicURL:            "https://ux.example.com"
		initAdminSecret:      "first-admin"
	}
}

"keys live 90 days unless set": test.#AddonRender & _a & {
	expect: components: velaux: properties: values: serviceKeyLifetime: "2160h"
}

"refuses a key lifetime that isn't a duration": test.#AddonRender & _a & {
	parameter: serviceKeyLifetime: "90 days"
	expect: error: =~"90 days"
}

"platform roles for sign-in groups": test.#AddonRender & _a & {
	parameter: platformRoles: "platform-admins": ["admin"]
	expect: components: velaux: properties: values: platformRoles: "platform-admins": ["admin"]
}

"Dex at another address, with its config in another Secret": test.#AddonRender & _a & {
	parameter: {dexServer: "http://dex.auth:5556", dexConfigSecret: "velaux-dex"}
	expect: components: velaux: properties: values: {dexServer: "http://dex.auth:5556", dexConfigSecret: "velaux-dex"}
}

"declares token integrations, with their claims' match defaulting to equals": test.#AddonRender & _a & {
	parameter: tokenIntegrations: [{
		name:     "ci"
		type:     "github"
		issuer:   "https://token.actions.githubusercontent.com"
		audience: "velaux"
		rules: [{claims: [{claim: "repository", value: "acme/platform"}], account: "hub-joiner", permissions: ["hubs-join"]}]
	}]
	expect: components: velaux: properties: values: tokenIntegrations: [{
		name: "ci"
		rules: [{claims: [{claim: "repository", op: "equals", value: "acme/platform"}], account: "hub-joiner", permissions: ["hubs-join"]}]
	}]
}

"an empty list of token integrations, so dropping them removes them": test.#AddonRender & _a & {
	expect: components: velaux: properties: values: tokenIntegrations: [] @exact()
}

"joins the Global Portal on this cluster, under its name": test.#AddonRender & _a & {
	parameter: {joinLocalPortal: true, localHubName: "hub-1"}
	expect: components: velaux: properties: values: {joinLocalPortal: true, localHubName: "hub-1"}
}

"joins another Global Portal, with the hub's own reach": test.#AddonRender & _a & {
	parameter: {
		portal: {
			url:             "https://portal.example.com"
			hubName:         "eu-1"
			hubURL:          "https://velaux-eu-1.example.com"
			hubLabels: region: "eu"
			keyAllowedFrom: ["203.0.113.0/24"]
			joinTokenSecret: "portal-join"
			portalCASecret:  "velaux-portal-server-tls"
		}
		portalAllowedConnectors: ["okta-eu", "local"]
		portalRequiredGroups: ["eu-access"]
	}
	expect: components: velaux: properties: values: {
		portal: {url: "https://portal.example.com", hubName: "eu-1", hubURL: "https://velaux-eu-1.example.com", hubLabels: region: "eu", keyAllowedFrom: ["203.0.113.0/24"], joinTokenSecret: "portal-join", portalCASecret: "velaux-portal-server-tls"} @exact()
		portalAllowedConnectors: ["okta-eu", "local"] @exact()
		portalRequiredGroups: ["eu-access"] @exact()
	}
}

"refuses joining two portals": test.#AddonRender & _a & {
	parameter: {joinLocalPortal: true, portal: {url: "https://portal.example.com", hubName: "eu-1", hubURL: "https://eu-1.example.com", joinTokenSecret: "portal-join"}}
	expect: error: =~"joinLocalPortal joins the Global Portal on this cluster and portal another one: set one"
}

"refuses a portal URL with a path": test.#AddonRender & _a & {
	parameter: portal: {url: "https://portal.example.com/ux", hubName: "eu-1", hubURL: "https://eu-1.example.com", joinTokenSecret: "portal-join"}
	expect: error: =~"portal\\.example\\.com/ux"
}

"serves plain http only unless asked": test.#AddonRender & _a & {
	expect: components: velaux: properties: values: {serviceTLS: false, joinLocalPortal: false}
}
