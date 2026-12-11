import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_guide0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: node-dashboards
	  namespace: default
	spec:
	  components:
	    - name: node-exporter-full
	      type: grafana-operator/v1alpha1/dashboard
	      properties:
	        source:
	          grafanaCom:
	            id: 1860
	        folder: Nodes
	"""#)

_dashboard0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-dashboards
	  namespace: default
	spec:
	  components:
	    - name: shop
	      type: grafana-operator/v1alpha1/folder
	      properties:
	        title: Shop
	    - name: node-exporter
	      type: grafana-operator/v1alpha1/dashboard
	      properties:
	        source:
	          grafanaCom:
	            id: 1860
	            revision: 37
	        folderRef: shop
	        datasources:
	          - inputName: DS_PROMETHEUS
	            datasourceName: Prometheus
	    - name: orders
	      type: grafana-operator/v1alpha1/dashboard
	      properties:
	        source:
	          json: |
	            {
	              "title": "Orders",
	              "panels": [
	                {
	                  "type": "timeseries",
	                  "title": "Requests",
	                  "gridPos": {"x": 0, "y": 0, "w": 24, "h": 8},
	                  "targets": [{"expr": "sum(rate(http_requests_total{job=\"orders\"}[5m]))"}]
	                }
	              ]
	            }
	        folderRef: shop
	"""#)

_datasource0: yaml.Unmarshal(#"""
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
	"""#)

_datasource1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: logs-datasource
	  namespace: default
	spec:
	  components:
	    - name: logs
	      type: grafana-operator/v1alpha1/datasource
	      properties:
	        name: Logs
	        type: loki
	        url: https://logs.example.com
	        jsonData:
	          httpHeaderName1: Authorization
	        secrets:
	          - field: httpHeaderValue1
	            prefix: 'Bearer '
	            secretRef:
	              name: logs-token
	              key: token
	"""#)

_folder0: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-folders
	  namespace: default
	spec:
	  components:
	    - name: teams
	      type: grafana-operator/v1alpha1/folder
	      properties:
	        title: Teams
	    - name: shop-orders
	      type: grafana-operator/v1alpha1/folder
	      properties:
	        title: Orders
	        parent: teams
	"""#)

_instance0: yaml.Unmarshal(#"""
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
	    - name: cloud-node-exporter
	      type: grafana-operator/v1alpha1/dashboard
	      properties:
	        source:
	          grafanaCom:
	            id: 1860
	        instanceSelector:
	          grafana: cloud
	"""#)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "../crates/grafana-operator/v1alpha1/definitions/" + strings.TrimPrefix(_c.type, "grafana-operator/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: _c.properties
}

"the guide's dashboard comes from grafana.com, into the grafana addon's Grafana": test.#ComponentRender & _comp & {
	_page: _guide0
	expect: output: spec: {
		grafanaCom: id: 1860
		folder: "Nodes"
		instanceSelector: matchLabels: "addons.oam.dev/grafana": "true"
	}
}

"the dashboard page's folder renders": test.#ComponentRender & _comp & {
	_page: _dashboard0
	expect: output: {kind: "GrafanaFolder", spec: title: "Shop"}
}

"the dashboard page's grafana.com dashboard maps its input to Prometheus": test.#ComponentRender & _comp & {
	_page: _dashboard0
	_i:    1
	expect: output: spec: {
		grafanaCom: {id: 1860, revision: 37}
		folderRef: "shop"
		datasources: [{inputName: "DS_PROMETHEUS", datasourceName: "Prometheus"}]
	}
}

"the dashboard page's JSON dashboard renders": test.#ComponentRender & _comp & {
	_page: _dashboard0
	_i:    2
	expect: output: spec: {json: =~#""title": "Orders""#, folderRef: "shop"}
}

"the datasource page's PostgreSQL reads its password from the Secret": test.#ComponentRender & _comp & {
	_page: _datasource0
	expect: output: spec: {
		datasource: {name: "Orders DB", type: "grafana-postgresql-datasource", user: "grafana", database: "orders", secureJsonData: password: "${password}"}
		valuesFrom: [{targetPath: "secureJsonData.password", valueFrom: secretKeyRef: {name: "orders-db-grafana", key: "password"}}]
	}
}

"the datasource page's Loki sends its token as a bearer header": test.#ComponentRender & _comp & {
	_page: _datasource1
	expect: output: spec: {
		datasource: {jsonData: httpHeaderName1: "Authorization", secureJsonData: httpHeaderValue1: "Bearer ${token}"}
		valuesFrom: [{targetPath: "secureJsonData.httpHeaderValue1", valueFrom: secretKeyRef: {name: "logs-token", key: "token"}}]
	}
}

"the folder page nests Orders in Teams": test.#ComponentRender & _comp & {
	_page: _folder0
	_i:    1
	expect: output: spec: {title: "Orders", parentFolderRef: "teams"}
}

"the instance page registers Grafana Cloud by token": test.#ComponentRender & _comp & {
	_page: _instance0
	expect: output: {
		metadata: labels: grafana: "cloud"
		spec: external: {url: "https://example.grafana.net", apiKey: {name: "grafana-cloud", key: "token"}}
	}
}

"the instance page's dashboard goes to Grafana Cloud": test.#ComponentRender & _comp & {
	_page: _instance0
	_i:    1
	expect: output: spec: instanceSelector: matchLabels: {grafana: "cloud"} @exact()
}
