// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/yaml"
	"strings"
	"vela/test"
)

_killHalf: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: nginx:1.27
	        ports:
	          - port: 80
	            expose: true
	      traits:
	        - type: scaler
	          properties:
	            replicas: 4
	  workflow:
	    steps:
	      - name: deploy
	        type: apply-component
	        properties:
	          component: web
	      - name: kill-half
	        type: chaos-mesh/v1alpha1/experiment
	        properties:
	          component: web
	          fault:
	            pod: {}
	          mode: fixed-percent
	          value: 50
	          duration: 2m
	          statusCheck:
	            url: http://web.shop.svc.cluster.local
	"""#)

_slowDB: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: orders
	spec:
	  components:
	    - name: api
	      type: webservice
	      properties:
	        image: ghcr.io/example/orders-api:1.4.0
	  workflow:
	    steps:
	      - name: deploy
	        type: apply-component
	        properties:
	          component: api
	      - name: slow-database
	        type: chaos-mesh/v1alpha1/experiment
	        properties:
	          component: api
	          fault:
	            network:
	              action: delay
	              delay:
	                latency: 200ms
	                jitter: 50ms
	              externalTargets:
	                - orders-db.example.com
	          mode: all
	          duration: 5m
	"""#)

_weekday: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: checkout
	      type: webservice
	      properties:
	        image: ghcr.io/example/checkout:2.1.0
	      traits:
	        - type: scaler
	          properties:
	            replicas: 3
	        - type: chaos-mesh/v1alpha1/schedule
	          properties:
	            schedule: "0 10 * * 1-5"
	            fault:
	              pod: {}
	"""#)

_http503: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: catalogue
	  namespace: shop
	spec:
	  components:
	    - name: search
	      type: webservice
	      properties:
	        image: ghcr.io/example/search:3.0.2
	        ports:
	          - port: 8080
	      traits:
	        - type: chaos-mesh/v1alpha1/schedule
	          properties:
	            schedule: "@hourly"
	            fault:
	              http:
	                port: 8080
	                action: replace
	                replace:
	                  code: 503
	            duration: 10m
	"""#)

// A running pod of an example's component.
_podOf: {
	_app: string
	_ns:  string
	_c:   string
	_n:   string
	out: {
		apiVersion: "v1"
		kind:       "Pod"
		metadata: {name: _n, namespace: _ns, labels: {"app.oam.dev/name": _app, "app.oam.dev/component": _c}}
		spec: containers: [{name: _c, image: "nginx"}]
	}
}

_step: {
	_page:      _
	_s:         _page.spec.workflow.steps[1]
	definition: _s.type
	crds: ["crds/chaos-mesh.yaml"]
	context: {appName: _page.metadata.name, namespace: _page.metadata.namespace, stepName: _s.name}
	parameter: _s.properties
	// What the step names its fault and check for this run.
	_name: "\(_page.metadata.name)-\(_s.name)-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(_page.metadata.namespace)/\(_page.metadata.name)/\(_s.name)/test-step-id")), 0, 10))"
	_made: {apiVersion: "chaos-mesh.org/v1alpha1", metadata: {name: _name, namespace: _page.metadata.namespace}}
	resources: [for i in ["a", "b", "c", "d"] {(_podOf & {_app: _page.metadata.name, _ns: _page.metadata.namespace, _c: _s.properties.component, _n: "\(_c)-\(i)"}).out}]
}

_trait: {
	_page:      _
	_c:         _page.spec.components[0]
	definition: _c.traits[len(_c.traits)-1].type
	context: {name: _c.name, appName: _page.metadata.name, namespace: _page.metadata.namespace}
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: _c.name
		spec: template: spec: containers: [{name: _c.name, image: _c.properties.image}]
	}
	parameter: _c.traits[len(_c.traits)-1].properties
}

"the page's kill-half step starts the health check and kills half the web pods": test.#WorkflowStepExec & _step & {
	_page: _killHalf
	_made: _
	expect: {
		phase: "running"
		resources: [_made & {
			kind: "StatusCheck"
			spec: {mode: "Continuous", duration: "2m", http: url: "http://web.shop.svc.cluster.local"}
		}, _made & {
			kind: "PodChaos"
			spec: {
				action: "pod-kill"
				mode:   "fixed-percent"
				value:  "50"
				selector: {namespaces: ["shop"], labelSelectors: {"app.oam.dev/name": "shop", "app.oam.dev/component": "web"}}
				duration: "2m"
			}
		}]
	}
}

"the page's slow-database step delays the api's calls to its database": test.#WorkflowStepExec & _step & {
	_page: _slowDB
	_made: _
	expect: {
		phase: "running"
		resources: [_made & {
			kind: "NetworkChaos"
			spec: {
				action:    "delay"
				direction: "to"
				delay: {latency: "200ms", jitter: "50ms"}
				externalTargets: ["orders-db.example.com"]
				mode:     "all"
				duration: "5m"
			}
		}]
	}
}

"the page's weekday schedule kills one checkout pod at 10:00": test.#TraitRender & _trait & {
	_page: _weekday
	expect: outputs: schedule: spec: {
		schedule: "0 10 * * 1-5"
		type:     "PodChaos"
		podChaos: {action: "pod-kill", mode: "one", selector: labelSelectors: {"app.oam.dev/name": "shop", "app.oam.dev/component": "checkout"}}
	}
}

"the page's hourly schedule answers with a 503 from one search pod": test.#TraitRender & _trait & {
	_page: _http503
	expect: outputs: schedule: spec: {
		schedule: "@hourly"
		type:     "HTTPChaos"
		httpChaos: {target: "Request", port: 8080, path: "*", replace: code: 503, mode: "one", duration: "10m"}
	}
}
