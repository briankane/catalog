// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_guidePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: default
	spec:
	  components:
	    - name: orders
	      type: webservice
	      properties:
	        image: quay.io/brancz/prometheus-example-app:v0.5.0
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: prometheus/v1alpha1/service-monitor
	          properties:
	            port: port-8080
	            interval: 15s
	    - name: orders-alerts
	      type: prometheus/v1alpha1/alert-rules
	      properties:
	        alerts:
	          - name: OrdersFailing
	            expr: sum(rate(http_requests_total{job="orders",code=~"5.."}[5m])) > 0
	            for: 5m
	            severity: critical
	            summary: orders is returning errors
	"""#)

_alert_rulesPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-alerts
	  namespace: default
	spec:
	  components:
	    - name: orders-slo
	      type: prometheus/v1alpha1/alert-rules
	      properties:
	        alerts:
	          - name: OrdersFailing
	            expr: sum(rate(http_requests_total{job="orders",code=~"5.."}[5m])) > 0
	            for: 5m
	            severity: critical
	            summary: orders is returning errors
	            description: '{{ $value }} errors a second over the last 5 minutes'
	        records:
	          - name: job:http_requests:rate5m
	            expr: sum by (job) (rate(http_requests_total[5m]))
	"""#)

_alertmanager_configPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-alerting
	  namespace: default
	spec:
	  components:
	    - name: shop-alerts
	      type: prometheus/v1alpha1/alertmanager-config
	      properties:
	        receivers:
	          - name: team-slack
	            slack:
	              secret: slack-webhook
	              channel: '#shop-alerts'
	        route:
	          receiver: team-slack
	          groupBy: [alertname]
	          matchers:
	            - label: severity
	              value: critical
	"""#)

_endpointPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: capacity-report
	  namespace: default
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: prom
	      type: prometheus/v1alpha1/endpoint
	  components:
	    - name: report
	      type: worker
	      properties:
	        image: ghcr.io/example/capacity-report:1.0.0
	        env:
	          - name: PROMETHEUS_URL
	            value: '$(source.prom.url)'
	"""#)

_pod_monitorPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: billing
	  namespace: default
	spec:
	  components:
	    - name: billing
	      type: webservice
	      properties:
	        image: quay.io/brancz/prometheus-example-app:v0.5.0
	        ports:
	          - port: 8080
	            name: metrics
	      traits:
	        - type: prometheus/v1alpha1/pod-monitor
	          properties:
	            port: metrics
	"""#)

_pod_monitorRayPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ray-lab
	  namespace: ml-team
	spec:
	  components:
	    - name: lab
	      type: kuberay/v1alpha1/ray-cluster
	      properties:
	        authSecret: ray-token
	      traits:
	        - type: prometheus/v1alpha1/pod-monitor
	          properties:
	            port: metrics
	            podTargetLabels:
	              - ray.io/cluster
	            bearerToken:
	              secret: ray-token
	              key: auth_token
	"""#)

_pod_monitorRayHeadPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ray-lab
	  namespace: ml-team
	spec:
	  components:
	    - name: lab
	      type: kuberay/v1alpha1/ray-cluster
	      properties:
	        authSecret: ray-token
	      traits:
	        - type: prometheus/v1alpha1/pod-monitor
	          properties:
	            port: metrics
	            podTargetLabels:
	              - ray.io/cluster
	            bearerToken:
	              secret: ray-token
	              key: auth_token
	            additionalEndpoints:
	              - port: as-metrics
	                pods:
	                  ray.io/node-type: head
	              - port: dash-metrics
	                pods:
	                  ray.io/node-type: head
	"""#)

_scrape_configPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: databases
	  namespace: default
	spec:
	  components:
	    - name: postgres
	      type: prometheus/v1alpha1/scrape-config
	      properties:
	        targets:
	          - db-1.example.com:9187
	          - db-2.example.com:9187
	        targetLabels:
	          env: prod
	        basicAuth:
	          secret: pg-exporter
	"""#)

_service_monitorPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: storefront
	  namespace: default
	spec:
	  components:
	    - name: catalog
	      type: webservice
	      properties:
	        image: quay.io/brancz/prometheus-example-app:v0.5.0
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: prometheus/v1alpha1/service-monitor
	          properties:
	            port: port-8080
	            interval: 15s
	"""#)
_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "../crates/prometheus/v1alpha1/definitions/" + strings.TrimPrefix(_c.type, "prometheus/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: _c.properties
}
_trait: {
	_page:      _
	_ci:        *0 | int
	_i:         *0 | int
	_c:         _page.spec.components[_ci]
	_t:         _c.traits[_i]
	definition: "../crates/prometheus/v1alpha1/definitions/" + strings.TrimPrefix(_t.type, "prometheus/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name}
	parameter: _t.properties
}

"the guide's app is scraped on port-8080 every 15s": test.#TraitRender & _trait & {
	_page: _guidePage
	expect: outputs: monitor: spec: {
		selector: matchLabels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "orders"}
		endpoints: [{port: "port-8080", interval: "15s", path: "/metrics"}]
	}
}

"the guide's alert fires on orders' errors": test.#ComponentRender & _comp & {
	_page: _guidePage
	_i:    1
	expect: output: spec: groups: [{name: "orders-alerts", rules: [{alert: "OrdersFailing", "for": "5m", labels: severity: "critical", annotations: summary: "orders is returning errors"}]}]
}

"the service-monitor page's trait renders": test.#TraitRender & _trait & {
	_page: _service_monitorPage
	expect: outputs: monitor: spec: endpoints: [{port: "port-8080", interval: "15s"}]
}

"the pod-monitor page's service is scraped on its named port": test.#TraitRender & _trait & {
	_page: _pod_monitorPage
	expect: outputs: monitor: spec: {
		selector: matchLabels: "app.oam.dev/component": "billing"
		podMetricsEndpoints: [{port: "metrics", portNumber?: _|_}]
	}
}

"the pod-monitor page's Ray cluster is scraped with its token, by reference, labelled with its cluster": test.#TraitRender & _trait & {
	_page: _pod_monitorRayPage
	expect: outputs: monitor: spec: {
		selector: matchLabels: {"app.oam.dev/component": "lab"} @exact()
		podTargetLabels: ["ray.io/cluster"] @exact()
		podMetricsEndpoints: [{port: "metrics", authorization: {type: "Bearer", credentials: {name: "ray-token", key: "auth_token"} @exact()}}]
	}
}

"the pod-monitor page's Ray head is scraped on its own ports too, with the cluster's token": test.#TraitRender & _trait & {
	_page: _pod_monitorRayHeadPage
	expect: outputs: monitor: spec: {
		selector: matchLabels: {"app.oam.dev/component": "lab"} @exact()
		podTargetLabels: ["ray.io/cluster"] @exact()
		podMetricsEndpoints: [{port: "metrics", relabelings?: _|_}, {
			port: "as-metrics"
			authorization: credentials: {name: "ray-token", key: "auth_token"} @exact()
			relabelings: [{action: "keep", sourceLabels: ["__meta_kubernetes_pod_label_ray_io_node_type", "__meta_kubernetes_pod_labelpresent_ray_io_node_type"], regex: "(head);true"}] @exact()
		}, {
			port: "dash-metrics"
			authorization: credentials: {name: "ray-token", key: "auth_token"} @exact()
			relabelings: [{action: "keep", regex: "(head);true"}] @exact()
		}] @exact()
	}
}

"the alert-rules page's alert and recording rule render": test.#ComponentRender & _comp & {
	_page: _alert_rulesPage
	expect: output: spec: groups: [{rules: [
		{alert: "OrdersFailing", annotations: description: "{{ $value }} errors a second over the last 5 minutes"},
		{record: "job:http_requests:rate5m", expr: "sum by (job) (rate(http_requests_total[5m]))"},
	]}]
}

"the scrape-config page's exporters render, their password by reference": test.#ComponentRender & _comp & {
	_page: _scrape_configPage
	expect: output: spec: {
		staticConfigs: [{targets: ["db-1.example.com:9187", "db-2.example.com:9187"], labels: env: "prod"}]
		basicAuth: {username: {name: "pg-exporter", key: "username"}, password: {name: "pg-exporter", key: "password"}}
	}
}

"the alertmanager-config page's Slack receiver renders, its URL by reference": test.#ComponentRender & _comp & {
	_page: _alertmanager_configPage
	expect: output: spec: {
		route: {receiver: "team-slack", groupBy: ["alertname"], matchers: [{name: "severity", value: "critical", matchType: "="}]}
		receivers: [{name: "team-slack", slackConfigs: [{apiURL: {name: "slack-webhook", key: "url"}, channel: "#shop-alerts"}]}]
	}
}

"the endpoint page's source gives the Prometheus URL": test.#SourceExec & {
	_s:         _endpointPage.spec.sources[0]
	definition: _s.type
	context: {name: _s.name, namespace: _endpointPage.metadata.namespace}
	parameter: *_s.properties | {}
	resources: [{
		apiVersion: "v1"
		kind:       "Service"
		metadata: {name: "prometheus-prometheus", namespace: "monitoring"}
		spec: ports: [{name: "http-web", port: 9090, targetPort: 9090}]
	}]
	expect: output: url: "http://prometheus-prometheus.monitoring.svc:9090"
}

