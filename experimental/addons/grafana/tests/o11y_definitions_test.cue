import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

// The examples on docs/moving-from-o11y-definitions.md, word for word: each "before" rendered by the released
// o11y-definitions addon's definitions, each "after" by grafana-operator's.

_shop0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-dashboards
	  namespace: default
	spec:
	  components:
	    - name: shop-overview
	      type: grafana-dashboard
	      properties:
	        uid: shop-overview
	        data: '{"uid": "shop-overview", "title": "Shop", "panels": []}'
	"""#)

_shop1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-dashboards
	  namespace: default
	spec:
	  components:
	    - name: shop-overview
	      type: grafana-dashboard
	      properties:
	        uid: shop-overview
	        data: '{"uid": "shop-overview", "title": "Shop", "panels": []}'
	  policies:
	    - name: keep-grafana-objects
	      type: garbage-collect
	      properties:
	        rules:
	          - selector:
	              componentTypes: [grafana-dashboard]
	            strategy: never
	"""#)

_shop2: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-dashboards
	  namespace: default
	spec:
	  components:
	    - name: shop-overview
	      type: grafana-operator/v1alpha1/dashboard
	      properties:
	        uid: shop-overview
	        source:
	          json: '{"uid": "shop-overview", "title": "Shop", "panels": []}'
	  policies:
	    - name: keep-grafana-objects
	      type: garbage-collect
	      properties:
	        rules:
	          - selector:
	              componentTypes: [grafana-dashboard]
	            strategy: never
	"""#)

_orders0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: default
	spec:
	  components:
	    - name: orders
	      type: webservice
	      properties:
	        image: ghcr.io/example/orders:1.0.0
	      traits:
	        - type: grafana-dashboard
	          properties:
	            data: |
	              {
	                "uid": "orders",
	                "title": "Orders",
	                "__inputs": [{"name": "DS_PROMETHEUS", "type": "datasource", "label": "Prometheus", "pluginId": "prometheus"}],
	                "panels": []
	              }
	"""#)

_orders1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: default
	spec:
	  components:
	    - name: orders
	      type: webservice
	      properties:
	        image: ghcr.io/example/orders:1.0.0
	    - name: orders-dashboard
	      type: grafana-operator/v1alpha1/dashboard
	      properties:
	        uid: orders
	        source:
	          json: |
	            {
	              "uid": "orders",
	              "title": "Orders",
	              "__inputs": [{"name": "DS_PROMETHEUS", "type": "datasource", "label": "Prometheus", "pluginId": "prometheus"}],
	              "panels": []
	            }
	        datasources:
	          - inputName: DS_PROMETHEUS
	            datasourceName: Prometheus
	  policies:
	    - name: keep-grafana-objects
	      type: garbage-collect
	      properties:
	        rules:
	          - selector:
	              traitTypes: [grafana-dashboard]
	            strategy: never
	"""#)

_nodes0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: node-dashboards
	  namespace: default
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: node-exporter
	        type: import-grafana-dashboard
	        properties:
	          uid: node-exporter
	          url: https://grafana.com/api/dashboards/1860/revisions/37/download
	"""#)

_nodes1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: node-dashboards
	  namespace: default
	spec:
	  components:
	    - name: node-exporter
	      type: grafana-operator/v1alpha1/dashboard
	      properties:
	        source:
	          grafanaCom:
	            id: 1860
	            revision: 37
	        datasources:
	          - inputName: DS_PROMETHEUS
	            datasourceName: Prometheus
	"""#)

_ordersDb0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-db-datasource
	  namespace: default
	spec:
	  components:
	    - name: orders-db
	      type: grafana-datasource
	      properties:
	        uid: orders-db
	        data: |
	          {
	            "name": "Orders DB",
	            "type": "grafana-postgresql-datasource",
	            "url": "orders-db.default.svc:5432",
	            "user": "grafana",
	            "database": "orders",
	            "access": "proxy",
	            "jsonData": {"sslmode": "disable"},
	            "secureJsonData": {"password": "s3cret"}
	          }
	"""#)

_ordersDb1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-db-datasource
	  namespace: default
	spec:
	  components:
	    - name: orders-db
	      type: grafana-operator/v1alpha1/datasource
	      properties:
	        uid: orders-db
	        name: Orders DB
	        type: grafana-postgresql-datasource
	        url: orders-db.default.svc:5432
	        user: grafana
	        database: orders
	        jsonData:
	          sslmode: disable
	        secrets:
	          - field: password
	            secretRef:
	              name: orders-db-grafana
	              key: password
	  policies:
	    - name: keep-grafana-objects
	      type: garbage-collect
	      properties:
	        rules:
	          - selector:
	              componentTypes: [grafana-datasource]
	            strategy: never
	"""#)

_steps0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: grafana-datasources
	  namespace: vela-system
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: prometheus
	        type: install-datasource-from-addon
	        properties:
	          type: prometheus
	          addonName: addon-prometheus-server
	      - name: loki
	        type: install-datasource-from-config
	        properties:
	          type: loki
	"""#)

_cloudDs: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: cloud-datasources
	  namespace: default
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: prom
	      type: prometheus/v1alpha1/endpoint
	  components:
	    - name: prometheus
	      type: grafana-operator/v1alpha1/datasource
	      properties:
	        name: Prometheus
	        type: prometheus
	        url: '$(source.prom.url)'
	        instanceSelector:
	          grafana: cloud
	"""#)

_k8s0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: grafana-kubernetes
	  namespace: vela-system
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: kubernetes-api
	        type: install-kubernetes-api-datasource
	"""#)

_k8s1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: grafana-kubernetes
	  namespace: vela-system
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: kubernetes-api
	        type: install-kubernetes-api-datasource
	  policies:
	    - name: keep-grafana-service-account
	      type: garbage-collect
	      properties:
	        rules:
	          - selector:
	              resourceTypes: [ServiceAccount]
	              resourceNames: [grafana]
	            strategy: never
	"""#)

_cloud0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: grafana-cloud
	  namespace: default
	spec:
	  components:
	    - name: cloud
	      type: grafana-access
	      properties:
	        name: cloud
	        endpoint: https://example.grafana.net
	        token: glsa_example
	"""#)

_cloud1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: grafana-cloud
	  namespace: default
	spec:
	  components:
	    - name: cloud
	      type: grafana-operator/v1alpha1/instance
	      properties:
	        url: https://example.grafana.net
	        labels:
	          grafana: cloud
	        auth:
	          apiKey:
	            secretRef:
	              name: grafana-cloud
	"""#)

_metrics: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: metrics-datasource
	  namespace: default
	spec:
	  components:
	    - name: metrics
	      type: grafana-operator/v1alpha1/datasource
	      properties:
	        name: Metrics
	        type: prometheus
	        url: https://metrics.example.com
	        basicAuthUser: grafana
	        secrets:
	          - field: basicAuthPassword
	            secretRef:
	              name: metrics-grafana
	              key: password
	"""#)

_o11y:     "../../../../addons/o11y-definitions/definitions/"
_operator: "../../grafana-operator/crates/grafana-operator/v1alpha1/definitions/"

// _comp renders component _i of an example, by its own type.
_comp: {
	_app: _
	_i:   *0 | int
	_c:   _app.spec.components[_i]
	definition: [
		if strings.HasPrefix(_c.type, "grafana-operator/") {_operator + strings.TrimPrefix(_c.type, "grafana-operator/v1alpha1/")},
		_o11y + _c.type,
	][0]
	context: {name: _c.name, namespace: _app.metadata.namespace}
	parameter: _c.properties
}

// _step runs workflow step _i of an example. vela-prism's API isn't served, so its applies are mocked.
_step: {
	_app:       _
	_i:         *0 | int
	_s:         _app.spec.workflow.steps[_i]
	definition: _o11y + _s.type
	context: {appName: _app.metadata.name, namespace: _app.metadata.namespace}
	if _s.properties != _|_ {
		parameter: _s.properties
	}
}

// _keep is the rule each step 2 adds, by its selector.
_keep: {
	_selector: {...}
	spec: policies: [{
		type: "garbage-collect"
		properties: rules: [{selector: _selector, strategy: "never"}]
	}, ...]
}

// The safe order's dashboard: the rule goes in beside the old component, unchanged, then the type is swapped.
_shop1: _keep & {_selector: componentTypes: ["grafana-dashboard"]}
_shop1: spec: components: _shop0.spec.components
_shop2: spec: policies:   _shop1.spec.policies

"before: a grafana-dashboard component is a vela-prism dashboard named uid@grafana": test.#ComponentRender & _comp & {
	_app: _shop0
	expect: output: {
		apiVersion: "o11y.prism.oam.dev/v1alpha1"
		kind:       "GrafanaDashboard"
		metadata: name: "shop-overview@default"
		spec: {uid: "shop-overview", title: "Shop", panels: []} @exact()
	}
}

"after: the dashboard component keeps the uid, from the same JSON, into this addon's Grafana": test.#ComponentRender & _comp & {
	_app: _shop2
	expect: output: {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "GrafanaDashboard"
		spec: {
			uid:  "shop-overview"
			json: _shop0.spec.components[0].properties.data
			instanceSelector: {
				matchLabels: {"addons.oam.dev/grafana": "true"} @exact()
			}
		}
	}
}

"before: the grafana-dashboard trait adds a data source picker for each input": test.#TraitRender & {
	_c:         _orders0.spec.components[0]
	definition: _o11y + "grafana-dashboard-trait"
	context: {name: _c.name, namespace: _orders0.metadata.namespace}
	parameter: _c.traits[0].properties
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name}
	expect: outputs: "grafana-dashboard-orders-default": {
		kind: "GrafanaDashboard"
		metadata: name: "orders@default"
		spec: templating: list: [{name: "DS_PROMETHEUS", type: "datasource", query: "prometheus"}]
	}
}

_orders1: _keep & {_selector: traitTypes: ["grafana-dashboard"]}
_orders1: spec: components: [{
	name:       _orders0.spec.components[0].name
	type:       _orders0.spec.components[0].type
	properties: _orders0.spec.components[0].properties
	traits?:    _|_
}, ...]

"after: the trait's dashboard is a component of the same app, its input mapped to Prometheus": test.#ComponentRender & _comp & {
	_app: _orders1
	_i:   1
	expect: output: spec: {
		uid:  "orders"
		json: =~#""__inputs": \[\{"name": "DS_PROMETHEUS""#
		datasources: [{inputName: "DS_PROMETHEUS", datasourceName: "Prometheus"}]
	}
}

"before: import-grafana-dashboard with a url fails before it fetches anything": test.#WorkflowStepExec & _step & {
	_app: _nodes0
	// The legacy op.#HTTPGet marshals its call whole, response.body still unset, so it fails from KubeVela 1.10 on.
	// Once workflow fixes it this case fails, and the page's note about it goes.
	expect: {
		phase:   "failed"
		message: =~"response.body: cannot convert incomplete value"
	}
}

"after: the dashboard comes from grafana.com, under the uid in its JSON": test.#ComponentRender & _comp & {
	_app: _nodes1
	expect: output: spec: {
		uid?: _|_
		grafanaCom: {id: 1860, revision: 37}
		datasources: [{inputName: "DS_PROMETHEUS", datasourceName: "Prometheus"}]
	}
}

"before: a grafana-datasource component carries its password inline": test.#ComponentRender & _comp & {
	_app: _ordersDb0
	expect: output: {
		kind: "GrafanaDatasource"
		metadata: name: "orders-db@default"
		spec: {name: "Orders DB", type: "grafana-postgresql-datasource", secureJsonData: password: "s3cret"}
	}
}

_ordersDb1: _keep & {_selector: componentTypes: ["grafana-datasource"]}

"after: the datasource component keeps the uid and reads the password from the Secret": test.#ComponentRender & _comp & {
	_app: _ordersDb1
	expect: output: spec: {
		datasource: {
			uid:      "orders-db"
			name:     "Orders DB"
			type:     "grafana-postgresql-datasource"
			url:      "orders-db.default.svc:5432"
			user:     "grafana"
			database: "orders"
			jsonData: sslmode:        "disable"
			secureJsonData: password: "${password}"
		}
		valuesFrom: [{targetPath: "secureJsonData.password", valueFrom: secretKeyRef: {name: "orders-db-grafana", key: "password"}}]
	}
}

"before: install-datasource-from-addon writes a data source per endpoint of the addon's Service": test.#WorkflowStepExec & _step & {
	_app: _steps0
	mocks: {
		"vela/ql": "#CollectServiceEndpoints": $returns: list: [{
			cluster: "local"
			endpoint: {host: "prometheus-server.o11y-system", port: 9090, portName: "http"}
		}]
		"vela/op": "#Apply": {}
	}
	expect: {
		phase: "succeeded"
		calls: "vela/op": "#Apply": [{$params: value: {
			kind: "GrafanaDatasource"
			metadata: name: "prometheus:local@default"
			spec: {type: "prometheus", url: "http://prometheus-server.o11y-system:9090"}
		}}]
	}
}

"before: install-datasource-from-config writes a data source per loki Config": test.#WorkflowStepExec & _step & {
	_app: _steps0
	_i:   1
	// Listing Configs is mocked: on KubeVela 1.12 the real call fails with "config factory not configured".
	mocks: "vela/op": {
		"#ListConfig": $returns: configs: [{name: "loki-vela", config: url: "http://loki.o11y-system:3100"}]
		"#Apply": {}
	}
	expect: {
		phase: "succeeded"
		calls: "vela/op": "#Apply": [{$params: value: {
			kind: "GrafanaDatasource"
			metadata: name: "loki_vela@default"
			spec: {type: "loki", url: "http://loki.o11y-system:3100"}
		}}]
	}
}

"after: a data source for another Grafana takes the prometheus addon's address": test.#ComponentRender & _comp & {
	_app: _cloudDs
	expect: output: spec: {
		datasource: {name: "Prometheus", type: "prometheus", url: "$(source.prom.url)"}
		instanceSelector: {
			matchLabels: {grafana: "cloud"} @exact()
		}
	}
}

_cloudDs: spec: sources: [{name: "prom", type: "prometheus/v1alpha1/endpoint"}]

"before: install-kubernetes-api-datasource, with the rule added, writes the ServiceAccount's token into a data source": test.#WorkflowStepExec & _step & {
	_app: _k8s1
	mocks: "vela/op": {
		"#Apply": {}
		"#Read": $returns: value: data: token: "dG9rZW4="
	}
	expect: {
		phase: "succeeded"
		calls: "vela/op": "#Apply": [
			{$params: value: {kind: "ServiceAccount", metadata: {name: "grafana", namespace: "o11y-system"}}},
			{$params: value: {kind: "Secret", metadata: name: "grafana-autogen"}},
			{$params: value: {
				kind: "GrafanaDatasource"
				metadata: name: "kubernetes-api@default"
				spec: secureJsonData: httpHeaderValue1: "Bearer token"
			}},
		]
	}
}

// The step stays while the rule goes in; deleting the Application then keeps only the ServiceAccount.
_k8s1: spec: workflow: _k8s0.spec.workflow
_k8s1: _keep & {_selector: {resourceTypes: ["ServiceAccount"], resourceNames: ["grafana"]}}

"before: grafana-access registers a Grafana with its token in the spec": test.#ComponentRender & _comp & {
	_app: _cloud0
	expect: output: {
		kind: "Grafana"
		metadata: name: "cloud"
		spec: {endpoint: "https://example.grafana.net", access: token: "glsa_example"}
	}
}

"after: the instance signs in with the token from the Secret, labelled for its dashboards": test.#ComponentRender & _comp & {
	_app: _cloud1
	expect: output: {
		kind: "Grafana"
		metadata: labels: grafana: "cloud"
		spec: external: {url: "https://example.grafana.net", apiKey: {name: "grafana-cloud", key: "token"}}
	}
}

"after: a Prometheus elsewhere signs in with basic auth, its password from the Secret": test.#ComponentRender & _comp & {
	_app: _metrics
	expect: output: spec: {
		datasource: {name: "Metrics", type: "prometheus", url: "https://metrics.example.com", basicAuth: true, basicAuthUser: "grafana", secureJsonData: basicAuthPassword: "${password}"}
		valuesFrom: [{targetPath: "secureJsonData.basicAuthPassword", valueFrom: secretKeyRef: {name: "metrics-grafana", key: "password"}}]
	}
}
