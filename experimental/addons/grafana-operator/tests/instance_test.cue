import "vela/test"

_instance: {
	definition: "../crates/grafana-operator/v1alpha1/definitions/instance"
	context: {name: "cloud", namespace: "o11y"}
}

"an external Grafana signed in to as an admin, by Secret": test.#ComponentRender & _instance & {
	parameter: {
		url:    "https://example.grafana.net"
		labels: team: "shop"
		auth: admin: secretRef: name: "grafana-cloud"
	}
	expect: output: {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "Grafana"
		metadata: {name: "cloud", labels: team: "shop"}
		spec: {
			external: {
				url: "https://example.grafana.net"
				adminUser: {name: "grafana-cloud", key: "username"} @exact()
				adminPassword: {name: "grafana-cloud", key: "password"} @exact()
			} @exact()
		} @exact()
	}
}

"an API key, other key names, and a self-signed certificate": test.#ComponentRender & _instance & {
	parameter: {
		url:                "https://grafana.internal"
		labels: team:       "shop"
		auth: apiKey: secretRef: {name: "grafana-token", key: "token"}
		insecureSkipVerify: true
	}
	expect: output: spec: external: {
		url: "https://grafana.internal"
		apiKey: {name: "grafana-token", key: "token"} @exact()
		tls: {insecureSkipVerify: true} @exact()
		adminUser?:     _|_
		adminPassword?: _|_
	}
}

"refuses an instance no definition could select": test.#ComponentRender & _instance & {
	parameter: {url: "https://grafana.internal", labels: {}, auth: apiKey: secretRef: name: "t"}
	expect: error: =~"give labels, which dashboards, data sources and folders select it by"
}

"refuses the grafana addon's own label": test.#ComponentRender & _instance & {
	parameter: {url: "https://grafana.internal", labels: "addons.oam.dev/grafana": "true", auth: apiKey: secretRef: name: "t"}
	expect: error: =~"addons.oam.dev/grafana is the grafana addon's own Grafana"
}

"healthy once the operator reaches it": test.#ComponentStatus & _instance & {
	parameter: {url: "https://grafana.internal", labels: team: "shop", auth: apiKey: secretRef: name: "t"}
	observed: output: status: {stage: "complete", stageStatus: "success", version: "13.4.0", conditions: [{type: "GrafanaReady", status: "True", reason: "GrafanaReady", message: "Grafana reconcile completed", lastTransitionTime: "2026-12-11T10:00:00Z"}]}
	expect: {
		healthy: true
		message: "Grafana 13.4.0 at https://grafana.internal"
		details: version: "13.4.0"
	}
}

"unhealthy when the operator can't sign in, with its error": test.#ComponentStatus & _instance & {
	parameter: {url: "https://grafana.internal", labels: team: "shop", auth: apiKey: secretRef: name: "t"}
	observed: output: status: {stage: "complete", stageStatus: "failed", lastMessage: "fetching version: 401 Unauthorized"}
	expect: {
		healthy: false
		message: "fetching version: 401 Unauthorized"
	}
}
