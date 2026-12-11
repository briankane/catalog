import "list"

datasource: {
	type:        "component"
	alias:       "Grafana Data Source"
	description: "A GrafanaDatasource: a data source grafana-operator keeps in Grafana, with any password or token read from a Secret by grafana-operator, never written into the app."
	attributes: {
		workload: {
			definition: {
				apiVersion: "grafana.integreatly.org/v1beta1"
				kind:       "GrafanaDatasource"
			}
			type: "grafanadatasources.grafana.integreatly.org"
		}
		status: {
			healthPolicy: #"""
				_c: *context.output.status.conditions | []
				_problems: [for c in _c if c.status == "True" if c.type == "NoMatchingInstance" || c.type == "InvalidSpec" {c}]
				isHealth: len(_problems) == 0 && len([for c in _c if c.type == "DatasourceSynchronized" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				import "strings"

				_c: *context.output.status.conditions | []
				_labels: *context.output.spec.instanceSelector.matchLabels | {}
				_selector: strings.Join([for k, v in _labels {"\(k)=\(v)"}], ",")
				_none: [for c in _c if c.status == "True" if c.type == "NoMatchingInstance" {c}]
				_problems: [for c in _c if c.status == "True" if c.type == "InvalidSpec" {"\(c.type): \(*c.message | c.reason)"}]
				_sync: [for c in _c if c.type == "DatasourceSynchronized" {*c.message | c.reason}]
				message: [
					if len(_none) > 0 {"No Grafana matches its instance selector \(_selector): is the grafana addon enabled with operator, or an instance labelled so?"},
					if len(_problems) > 0 {_problems[0]},
					if len(_sync) > 0 {_sync[0]},
					"Waiting for grafana-operator to apply it",
				][0]
				"""#
			details: #"""
				uid: *context.output.status.uid | ""
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "GrafanaDatasource"
		metadata: name: context.name
		spec: {
			instanceSelector: matchLabels: [if parameter.instanceSelector != _|_ {parameter.instanceSelector}, {"addons.oam.dev/grafana": "true"}][0]
			// The grafana addon's Grafana sits in its own namespace, never the app's.
			allowCrossNamespaceImport: true
			datasource: {
				name:      [if parameter.name != _|_ {parameter.name}, context.name][0]
				type:      parameter.type
				access:    parameter.access
				isDefault: parameter.isDefault
				if parameter.url != _|_ {url: parameter.url}
				if parameter.uid != _|_ {uid: parameter.uid}
				if parameter.user != _|_ {user: parameter.user}
				if parameter.database != _|_ {database: parameter.database}
				if parameter.basicAuthUser != _|_ {
					basicAuth:     true
					basicAuthUser: parameter.basicAuthUser
				}
				if parameter.jsonData != _|_ {jsonData: parameter.jsonData}
				// grafana-operator swaps each ${key} for the Secret's value as it sends the model to Grafana.
				if parameter.secrets != _|_ {
					secureJsonData: {for s in parameter.secrets {(s.field): "\(*s.prefix | "")${\(s.secretRef.key)}"}}
				}
			}
			if parameter.secrets != _|_ {
				valuesFrom: [for s in parameter.secrets {
					targetPath: "secureJsonData.\(s.field)"
					valueFrom: secretKeyRef: {name: s.secretRef.name, key: s.secretRef.key}
				}]
			}
		}
	}

	_fields: [for s in *parameter.secrets | [] {s.field}]
	errs: [for i, f in _fields if list.Contains(list.Drop(_fields, i+1), f) {"secrets has \(f) twice"}]

	parameter: {
		// +usage=The name Grafana lists it under, which dashboards pick it by. Default: the component's name
		// +ui:label=Name
		// +ui:placeholder=Prometheus
		name?: string & !=""
		// +usage=The data source plugin, such as prometheus, loki, tempo, elasticsearch or grafana-postgresql-datasource
		// +ui:label=Type
		// +ui:placeholder=prometheus
		type: =~"^[a-z0-9][-a-z0-9]*$"
		// +usage=Where Grafana reaches it, such as http://prometheus-prometheus.monitoring.svc:9090
		// +ui:label=URL
		// +ui:placeholder=http://prometheus-prometheus.monitoring.svc:9090
		url?: string & !=""
		// +usage=proxy: Grafana's server queries it. direct: the browser does
		// +ui:advanced
		// +ui:label=Access
		// +ui:optionLabel=proxy:Server (proxy)
		// +ui:optionLabel=direct:Browser (direct)
		access: *"proxy" | "direct"
		// +usage=Make it the data source a new panel starts with
		// +ui:label=Default
		isDefault: *false | bool
		// +usage=Its uid in Grafana, fixed once made, which dashboards may name it by. Default: one grafana-operator picks
		// +ui:advanced
		// +ui:label=UID
		uid?: =~"^[a-zA-Z0-9_-]{1,40}$"
		// +usage=User to sign in to a database as, for SQL data sources
		// +ui:advanced
		// +ui:label=User
		user?: string & !=""
		// +usage=Database to query, for SQL data sources
		// +ui:advanced
		// +ui:label=Database
		database?: string & !=""
		// +usage=Turns on basic auth, signing in as this user. Its password goes in secrets, as basicAuthPassword
		// +ui:advanced
		// +ui:label=Basic Auth User
		basicAuthUser?: string & !=""
		// +usage=The plugin's settings, as Grafana's data source API takes them in jsonData, such as httpMethod: POST or sslmode: disable
		// +ui:advanced
		// +ui:label=Settings
		// +ui:type=YAML
		jsonData?: {...}
		// +usage=Secure settings read from Secrets in the app's namespace by grafana-operator, each one a field of the plugin's secureJsonData, such as password, basicAuthPassword or httpHeaderValue1
		// +ui:label=Secrets
		// +ui:rowKey=field
		// +ui:itemLabel=field
		secrets?: [...{
			// +usage=The secureJsonData field it fills
			// +ui:label=Field
			// +ui:placeholder=basicAuthPassword
			field: =~"^[a-zA-Z][a-zA-Z0-9]*$"
			// +usage=Text before the Secret's value, such as Bearer followed by a space for an Authorization header
			// +ui:label=Prefix
			// +ui:placeholder=Bearer
			prefix?: string
			// +usage=The Secret and key holding the value
			// +ui:label=Secret
			secretRef: {
				// +usage=The Secret's name, in the app's namespace
				// +ui:label=Name
				name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
				// +usage=The key holding the value
				// +ui:label=Key
				// +ui:placeholder=password
				key: =~"^[-._a-zA-Z0-9]+$"
			}
		}]
		// +usage=Labels of the Grafana instances to put it in, fixed once made. Default: the grafana addon's own, addons.oam.dev/grafana=true
		// +ui:advanced
		// +ui:label=Instance Selector
		instanceSelector?: [string]: string
	}
}
