import "vela/test"

_datasource: {
	definition: "../crates/grafana-operator/v1alpha1/definitions/datasource"
	context: {name: "orders-db", namespace: "shop"}
}

"a data source with no credentials, named for the component": test.#ComponentRender & _datasource & {
	parameter: {type: "prometheus", url: "http://prometheus-prometheus.monitoring.svc:9090"}
	expect: output: {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "GrafanaDatasource"
		metadata: name: "orders-db"
		spec: {
			instanceSelector: {matchLabels: {"addons.oam.dev/grafana": "true"} @exact()} @exact()
			allowCrossNamespaceImport: true
			datasource: {
				name:      "orders-db"
				type:      "prometheus"
				url:       "http://prometheus-prometheus.monitoring.svc:9090"
				access:    "proxy"
				isDefault: false
			} @exact()
			valuesFrom?: _|_
		} @exact()
	}
}

"a password by Secret reference: the model holds a placeholder, never the value": test.#ComponentRender & _datasource & {
	parameter: {
		name:          "Orders DB"
		type:          "grafana-postgresql-datasource"
		url:           "orders-db.shop.svc:5432"
		user:          "grafana"
		database:      "orders"
		uid:           "orders-db"
		isDefault:     true
		jsonData:      {sslmode: "disable"}
		secrets: [{field: "password", secretRef: {name: "orders-db-grafana", key: "password"}}]
	}
	expect: output: spec: {
		datasource: {
			name:      "Orders DB"
			type:      "grafana-postgresql-datasource"
			url:       "orders-db.shop.svc:5432"
			access:    "proxy"
			isDefault: true
			user:      "grafana"
			database:  "orders"
			uid:       "orders-db"
			jsonData: {sslmode: "disable"} @exact()
			secureJsonData: {password: "${password}"} @exact()
		} @exact()
		valuesFrom: [{targetPath: "secureJsonData.password", valueFrom: secretKeyRef: {name: "orders-db-grafana", key: "password"}}] @exact()
	}
}

"basic auth, and a bearer header built around the secret": test.#ComponentRender & _datasource & {
	parameter: {
		type:          "loki"
		url:           "https://logs.example.com"
		basicAuthUser: "grafana"
		jsonData: httpHeaderName1: "X-Scope-OrgID"
		secrets: [
			{field: "basicAuthPassword", secretRef: {name: "logs", key: "password"}},
			{field: "httpHeaderValue1", prefix: "Bearer ", secretRef: {name: "logs", key: "token"}},
		]
	}
	expect: output: spec: {
		datasource: {
			basicAuth:     true
			basicAuthUser: "grafana"
			secureJsonData: {basicAuthPassword: "${password}", httpHeaderValue1: "Bearer ${token}"} @exact()
		}
		valuesFrom: [
			{targetPath: "secureJsonData.basicAuthPassword", valueFrom: secretKeyRef: {name: "logs", key: "password"}},
			{targetPath: "secureJsonData.httpHeaderValue1", valueFrom: secretKeyRef: {name: "logs", key: "token"}},
		] @exact()
	}
}

"refuses one secure field twice": test.#ComponentRender & _datasource & {
	parameter: {
		type: "loki"
		url:  "http://loki:3100"
		secrets: [
			{field: "basicAuthPassword", secretRef: {name: "a", key: "p"}},
			{field: "basicAuthPassword", secretRef: {name: "b", key: "p"}},
		]
	}
	expect: error: =~"secrets has basicAuthPassword twice"
}

"refuses a Secret key the operator can't put in a placeholder": test.#ComponentRender & _datasource & {
	parameter: {type: "loki", url: "http://loki:3100", secrets: [{field: "basicAuthPassword", secretRef: {name: "a", key: "pass word"}}]}
	expect: error: =~"pass word"
}

"refuses a data source with no type": test.#ComponentRender & _datasource & {
	parameter: {url: "http://loki:3100"}
	expect: error: =~"type"
}

"healthy once synchronized": test.#ComponentStatus & _datasource & {
	parameter: {type: "loki", url: "http://loki:3100"}
	observed: output: status: {uid: "abc", conditions: [{type: "DatasourceSynchronized", status: "True", reason: "ApplySuccessful", message: "Datasource was successfully applied to 1 instances", lastTransitionTime: "2026-12-11T10:00:00Z"}]}
	expect: {
		healthy: true
		message: "Datasource was successfully applied to 1 instances"
		details: uid: "abc"
	}
}

"unhealthy when its Secret is missing": test.#ComponentStatus & _datasource & {
	parameter: {type: "loki", url: "http://loki:3100", secrets: [{field: "basicAuthPassword", secretRef: {name: "logs", key: "password"}}]}
	observed: output: status: conditions: [{type: "DatasourceSynchronized", status: "False", reason: "ApplyFailed", message: "Datasource failed to be applied for 1 out of 1 instances. Errors:\n- grafana/grafana: getting referenced value: secrets \"logs\" not found", lastTransitionTime: "2026-12-11T10:00:00Z"}]
	expect: {
		healthy: false
		message: =~"secrets \"logs\" not found"
	}
}

"unhealthy when no Grafana matches": test.#ComponentStatus & _datasource & {
	parameter: {type: "loki", url: "http://loki:3100", instanceSelector: team: "shop"}
	observed: output: status: conditions: [{type: "NoMatchingInstance", status: "True", reason: "EmptyAPIReply", message: "None of the available Grafana instances matched the selector, skipping reconciliation", lastTransitionTime: "2026-12-11T10:00:00Z"}]
	expect: {
		healthy: false
		message: "No Grafana matches its instance selector team=shop: is the grafana addon enabled with operator, or an instance labelled so?"
	}
}
