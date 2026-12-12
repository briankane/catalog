// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_pod_logsPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: team-web
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: nginx:1.29
	      traits:
	        - type: alloy/v1alpha1/pod-logs
	          properties:
	            labels:
	              - name: team
	                value: web
	"""#)

_otlpPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: hotrod
	  namespace: team-web
	spec:
	  components:
	    - name: hotrod
	      type: webservice
	      properties:
	        image: jaegertracing/example-hotrod:1.76.0
	        args: [all]
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: alloy/v1alpha1/otlp
	          properties:
	            protocol: http/protobuf
	"""#)

_profilesPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: checkout
	  namespace: team-web
	spec:
	  components:
	    - name: checkout
	      type: webservice
	      properties:
	        image: registry.example.com/checkout:1.4.0
	        ports:
	          - port: 6060
	      traits:
	        - type: alloy/v1alpha1/profiles
	          properties:
	            port: 6060
	            types: [cpu, memory, goroutine]
	"""#)

_trait: {
	_page: _
	_c:    _page.spec.components[0]
	_t:    _c.traits[0]
	definition: "../crates/alloy/v1alpha1/definitions/" + strings.TrimPrefix(_t.type, "alloy/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name, spec: template: spec: containers: [{name: _c.name, image: _c.properties.image}]}
	parameter: _t.properties
}

"the pod-logs page's shop sends its lines as team-web/shop, labelled team=web": test.#TraitRender & _trait & {
	_page: _pod_logsPage
	expect: outputs: "pod-logs": spec: {
		selector: matchLabels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "shop"}
		relabelings: [{targetLabel: "job", replacement: "team-web/shop"}, {targetLabel: "team", replacement: "web"}] @exact()
	}
}

"the otlp page's hotrod sends over HTTP to 4318": test.#TraitRender & _trait & {
	_page: _otlpPage
	expect: output: spec: template: spec: containers: [{name: "hotrod", env: [{name: "OTEL_EXPORTER_OTLP_ENDPOINT", value: "http://alloy.alloy.svc:4318"}, {value: "http/protobuf"}, ...]}]
}

"the profiles page's checkout is pulled for cpu, memory and goroutines on 6060": test.#TraitRender & _trait & {
	_page: _profilesPage
	expect: output: spec: template: metadata: annotations: {
		"profiles.grafana.com/cpu.scrape":       "true"
		"profiles.grafana.com/memory.port":      "6060"
		"profiles.grafana.com/goroutine.scrape": "true"
	}
}
