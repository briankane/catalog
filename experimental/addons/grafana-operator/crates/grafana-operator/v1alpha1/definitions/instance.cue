instance: {
	type:        "component"
	alias:       "Grafana Instance"
	description: "An external Grafana, one grafana-operator didn't deploy, such as Grafana Cloud: labelled for dashboards, data sources and folders to select it, signed in to by Secret."
	attributes: {
		workload: {
			definition: {
				apiVersion: "grafana.integreatly.org/v1beta1"
				kind:       "Grafana"
			}
			type: "grafanas.grafana.integreatly.org"
		}
		status: {
			healthPolicy: #"""
				_c: *context.output.status.conditions | []
				isHealth: len([for c in _c if c.type == "GrafanaReady" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_ready: len([for c in *_s.conditions | [] if c.type == "GrafanaReady" && c.status == "True" {c}]) > 0
				message: [
					if _ready {"Grafana \(*_s.version | "") at \(context.output.spec.external.url)"},
					if _s.lastMessage != _|_ if _s.lastMessage != "" {_s.lastMessage},
					"Waiting for grafana-operator to reach it",
				][0]
				"""#
			details: #"""
				version: *context.output.status.version | ""
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "Grafana"
		metadata: {
			name:   context.name
			labels: parameter.labels
		}
		spec: external: {
			url: parameter.url
			if parameter.auth.admin != _|_ {
				adminUser: {name: parameter.auth.admin.secretRef.name, key: parameter.auth.admin.secretRef.userKey}
				adminPassword: {name: parameter.auth.admin.secretRef.name, key: parameter.auth.admin.secretRef.passwordKey}
			}
			if parameter.auth.apiKey != _|_ {
				apiKey: {name: parameter.auth.apiKey.secretRef.name, key: parameter.auth.apiKey.secretRef.key}
			}
			if parameter.insecureSkipVerify {tls: insecureSkipVerify: true}
		}
	}

	errs: [
		if len(parameter.labels) == 0 {"give labels, which dashboards, data sources and folders select it by"},
		if parameter.labels["addons.oam.dev/grafana"] != _|_ {"addons.oam.dev/grafana is the grafana addon's own Grafana: label this instance another way"},
	]

	parameter: {
		// +usage=Grafana's URL, as grafana-operator in the cluster reaches it
		// +ui:label=URL
		// +ui:placeholder=https://example.grafana.net
		url: =~"^https?://"
		// +usage=Labels on the instance. A dashboard, data source or folder goes to it when its instance selector matches them
		// +ui:label=Labels
		labels: [string]: string
		// +usage=How grafana-operator signs in: as an admin, or with a service account token
		// +ui:label=Sign In
		// +ui:oneOf
		auth: close({
			// +usage=An admin's username and password, from a Secret in the app's namespace
			// +ui:label=Admin
			admin: {
				// +usage=The Secret holding them
				// +ui:label=Secret
				secretRef: {
					// +usage=The Secret's name
					// +ui:label=Name
					name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
					// +usage=The key holding the username. Default: username
					// +ui:label=Username Key
					userKey: *"username" | =~"^[-._a-zA-Z0-9]+$"
					// +usage=The key holding the password. Default: password
					// +ui:label=Password Key
					passwordKey: *"password" | =~"^[-._a-zA-Z0-9]+$"
				}
			}
		}) | close({
			// +usage=A service account token, from a Secret in the app's namespace
			// +ui:label=Token
			apiKey: {
				// +usage=The Secret holding it
				// +ui:label=Secret
				secretRef: {
					// +usage=The Secret's name
					// +ui:label=Name
					name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
					// +usage=The key holding the token. Default: token
					// +ui:label=Key
					key: *"token" | =~"^[-._a-zA-Z0-9]+$"
				}
			}
		})
		// +usage=Accept any certificate Grafana presents, such as a self-signed one
		// +ui:advanced
		// +ui:label=Skip TLS Verify
		insecureSkipVerify: *false | bool
	}
}
