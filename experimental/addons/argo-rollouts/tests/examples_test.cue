// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_guide: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: default
	spec:
	  components:
	    - name: storefront
	      type: webservice
	      properties:
	        image: argoproj/rollouts-demo:blue
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: argo-rollouts/v1alpha1/rollout
	          properties:
	            replicas: 5
	            canary:
	              steps:
	                - setWeight: 20
	                - pause: {}
	                - setWeight: 60
	                - pause:
	                    duration: 2m
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	      - name: canary-paused
	        type: argo-rollouts/v1alpha1/wait
	        properties:
	          component: storefront
	          until: Paused
	      - name: approve
	        type: suspend
	      - name: promote
	        type: argo-rollouts/v1alpha1/promote
	        properties:
	          component: storefront
	      - name: finished
	        type: argo-rollouts/v1alpha1/wait
	        properties:
	          component: storefront
	"""#)

_gatewayPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: default
	spec:
	  components:
	    - name: eg
	      type: envoy-gateway/v1alpha1/gateway
	    - name: canary-answers
	      type: argo-rollouts/v1alpha1/analysis-template
	      properties:
	        metrics:
	          - name: answers
	            interval: 10s
	            count: 3
	            successCondition: result != ""
	            failureLimit: 0
	            provider:
	              web:
	                url: http://storefront-canary.default.svc:8080/color
	                jsonPath: "{$}"
	    - name: storefront
	      type: webservice
	      properties:
	        image: argoproj/rollouts-demo:blue
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: argo-rollouts/v1alpha1/rollout
	          properties:
	            replicas: 3
	            canary:
	              steps:
	                - setWeight: 20
	                - analysis:
	                    templates:
	                      - name: canary-answers
	                - setWeight: 50
	                - pause:
	                    duration: 5m
	              trafficRouting:
	                gatewayAPI:
	                  gateway: eg
	                  hostnames:
	                    - shop.example.com
	                  port: 8080
	  policies:
	    - name: keep-route-weights
	      type: apply-once
	      properties:
	        enable: true
	        rules:
	          - selector:
	              componentNames:
	                - storefront
	              resourceTypes:
	                - HTTPRoute
	            strategy:
	              path:
	                - spec.rules
	              affect: onStateKeep
	"""#)

_blueGreenPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: billing
	  namespace: default
	spec:
	  components:
	    - name: invoices
	      type: webservice
	      properties:
	        image: argoproj/rollouts-demo:blue
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: argo-rollouts/v1alpha1/rollout
	          properties:
	            strategy: blueGreen
	            replicas: 2
	            blueGreen:
	              port: 8080
	"""#)

_templatePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-analysis
	  namespace: default
	spec:
	  components:
	    - name: success-rate
	      type: argo-rollouts/v1alpha1/analysis-template
	      properties:
	        args:
	          - name: service
	        metrics:
	          - name: success-rate
	            interval: 1m
	            count: 5
	            successCondition: result[0] >= 0.95
	            failureLimit: 1
	            provider:
	              prometheus:
	                query: sum(rate(http_requests_total{job="{{args.service}}",code!~"5.."}[1m])) / sum(rate(http_requests_total{job="{{args.service}}"}[1m]))
	"""#)

_promotePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: default
	spec:
	  components:
	    - name: storefront
	      type: webservice
	      properties:
	        image: argoproj/rollouts-demo:yellow
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: argo-rollouts/v1alpha1/rollout
	          properties:
	            replicas: 5
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	      - name: approve
	        type: suspend
	      - name: promote
	        type: argo-rollouts/v1alpha1/promote
	        properties:
	          component: storefront
	          full: true
	"""#)

_abortPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: default
	spec:
	  components:
	    - name: storefront
	      type: webservice
	      properties:
	        image: argoproj/rollouts-demo:yellow
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: argo-rollouts/v1alpha1/rollout
	          properties:
	            replicas: 5
	            canary:
	              steps:
	                - setWeight: 20
	                - pause: {}
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	      - name: finished
	        type: argo-rollouts/v1alpha1/wait
	        timeout: 1m
	        properties:
	          component: storefront
	      - name: give-up
	        type: argo-rollouts/v1alpha1/abort
	        if: status.finished.timeout
	        properties:
	          component: storefront
	"""#)

_waitPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: default
	spec:
	  components:
	    - name: storefront
	      type: webservice
	      properties:
	        image: argoproj/rollouts-demo:yellow
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: argo-rollouts/v1alpha1/rollout
	          properties:
	            replicas: 5
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	      - name: canary-paused
	        type: argo-rollouts/v1alpha1/wait
	        properties:
	          component: storefront
	          until: Paused
	"""#)

_analysisPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: default
	spec:
	  components:
	    - name: storefront
	      type: webservice
	      properties:
	        image: argoproj/rollouts-demo:yellow
	        ports:
	          - port: 8080
	            expose: true
	    - name: serves-yellow
	      type: argo-rollouts/v1alpha1/analysis-template
	      properties:
	        args:
	          - name: service
	        metrics:
	          - name: color
	            interval: 10s
	            count: 3
	            successCondition: result == "yellow"
	            failureLimit: 0
	            provider:
	              web:
	                url: http://{{args.service}}.staging.svc:8080/color
	                jsonPath: "{$}"
	  policies:
	    - name: staging
	      type: topology
	      properties:
	        clusters:
	          - local
	        namespace: staging
	    - name: production
	      type: topology
	      properties:
	        clusters:
	          - local
	        namespace: production
	  workflow:
	    steps:
	      - name: deploy-staging
	        type: deploy
	        properties:
	          policies:
	            - staging
	      - name: staging-healthy
	        type: argo-rollouts/v1alpha1/analysis
	        properties:
	          template: serves-yellow
	          namespace: staging
	          args:
	            - name: service
	              value: storefront
	      - name: deploy-production
	        type: deploy
	        properties:
	          policies:
	            - production
	"""#)

_analysisClustersPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: default
	spec:
	  components:
	    - name: storefront
	      type: webservice
	      properties:
	        image: argoproj/rollouts-demo:yellow
	        ports:
	          - port: 8080
	            expose: true
	  policies:
	    - name: staging
	      type: topology
	      properties:
	        clusters:
	          - staging
	    - name: production
	      type: topology
	      properties:
	        clusters:
	          - production
	  workflow:
	    steps:
	      - name: deploy-staging
	        type: deploy
	        properties:
	          policies:
	            - staging
	      - name: staging-healthy
	        type: argo-rollouts/v1alpha1/analysis
	        properties:
	          template: success-rate
	          cluster: staging
	          args:
	            - name: service
	              value: storefront
	      - name: deploy-production
	        type: deploy
	        properties:
	          policies:
	            - production
	"""#)

_defs: "../crates/argo-rollouts/v1alpha1/definitions/"

_trait: {
	_page:      _
	_ci:        *0 | int
	_c:         _page.spec.components[_ci]
	_t:         _c.traits[0]
	definition: _defs + "rollout"
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	workload: {apiVersion: "apps/v1", kind: "Deployment"}
	parameter: _t.properties
}

_step: {
	_page:      _
	_i:         int
	_s:         _page.spec.workflow.steps[_i]
	definition: _s.type
	crds: ["crds/argo-rollouts.yaml"]
	context: namespace: _page.metadata.namespace
	parameter: _s.properties
}

// The page's Rollout paused at its second step, as Argo Rollouts reports it.
_paused: {
	_ns:        string
	_steps:     *[{setWeight: 20}, {pause: {}}, {setWeight: 60}, {pause: duration: "2m"}] | [...]
	apiVersion: "argoproj.io/v1alpha1"
	kind:       "Rollout"
	metadata: {name: "storefront", namespace: _ns, generation: 1}
	spec: strategy: canary: steps: _steps
	status: {phase: "Paused", message: "CanaryPauseStep", currentStepIndex: 1, observedGeneration: "1", replicas: 5, updatedReplicas: 1}
}

"the guide's canary steps a fifth, waits for a promote, then 60% for two minutes": test.#TraitRender & _trait & {
	_page: _guide
	expect: outputs: rollout: spec: {
		replicas: 5
		workloadRef: name: "storefront"
		strategy: canary: steps: [{setWeight: 20}, {pause: {}}, {setWeight: 60}, {pause: duration: "2m"}]
	}
}

"the guide's wait stops at the pause": test.#WorkflowStepExec & _step & {
	_page: _guide
	_i:    1
	resources: [_paused & {_ns: "default"}]
	expect: {phase: "succeeded", message: "Rollout storefront is paused at step 2 of 4 (CanaryPauseStep)"}
}

"the guide's promote runs the plugin on storefront": test.#WorkflowStepExec & _step & {
	_page: _guide
	_i:    3
	resources: [_paused & {_ns: "default"}]
	expect: {phase: "running", message: "Promoting Rollout storefront from step 2 of 4"}
}

"the rollout page's Gateway API canary renders the route, the canary Service and the analysis": test.#TraitRender & _trait & {
	_page: _gatewayPage
	_ci:   2
	expect: outputs: {
		rollout: spec: strategy: canary: {
			steps: [{setWeight: 20}, {analysis: {templates: [{templateName: "canary-answers"}]}}, {setWeight: 50}, {pause: duration: "5m"}]
			trafficRouting: plugins: "argoproj-labs/gatewayAPI": {httpRoute: "storefront", namespace: "default"}
			canaryService: "storefront-canary"
		}
		"canary-service": spec: ports: [{port: 8080}]
		route: spec: {
			parentRefs: [{name: "eg"}]
			hostnames: ["shop.example.com"]
		}
	}
}

"the rollout page's check asks the canary Service for its colour": test.#ComponentRender & {
	_c:         _gatewayPage.spec.components[1]
	definition: _defs + "analysis-template"
	context: {name: _c.name, namespace: _gatewayPage.metadata.namespace}
	parameter: _c.properties
	expect: output: {
		kind: "AnalysisTemplate"
		metadata: name: "canary-answers"
		spec: metrics: [{name: "answers", count: 3, failureLimit: 0, successCondition: "result != \"\"", provider: web: {url: "http://storefront-canary.default.svc:8080/color", jsonPath: "{$}"}}]
	}
}

"the rollout page's blue-green renders the preview Service": test.#TraitRender & _trait & {
	_page: _blueGreenPage
	expect: outputs: {
		rollout: spec: {replicas: 2, strategy: blueGreen: {activeService: "invoices", previewService: "invoices-preview", autoPromotionEnabled: false}}
		"preview-service": spec: ports: [{port: 8080}]
	}
}

"the analysis-template page's template queries the prometheus addon's Prometheus": test.#ComponentRender & {
	_c:         _templatePage.spec.components[0]
	definition: _defs + "analysis-template"
	context: {name: _c.name, namespace: _templatePage.metadata.namespace}
	parameter: _c.properties
	expect: output: {
		kind: "AnalysisTemplate"
		spec: {
			args: [{name: "service"}]
			metrics: [{name: "success-rate", count: 5, failureLimit: 1, provider: prometheus: {address: "http://prometheus-prometheus.monitoring.svc:9090", query: =~"args.service"}}]
		}
	}
}

"the promote page's step promotes to the end": test.#WorkflowStepExec & _step & {
	_page: _promotePage
	_i:    2
	resources: [_paused & {_ns: "default"}]
	expect: {phase: "running", message: "Promoting Rollout storefront to the end from step 2 of 4"}
}

"the abort page's canary waits at a fifth for a promote": test.#TraitRender & _trait & {
	_page: _abortPage
	expect: outputs: rollout: spec: {
		replicas: 5
		strategy: canary: steps: [{setWeight: 20}, {pause: {}}]
	}
}

"the abort page's step aborts storefront": test.#WorkflowStepExec & _step & {
	_page: _abortPage
	_i:    2
	resources: [_paused & {_ns: "default", _steps: [{setWeight: 20}, {pause: {}}]}]
	expect: {phase: "running", message: "Aborting Rollout storefront at step 2 of 2"}
}

"the wait page's step stops at the pause": test.#WorkflowStepExec & _step & {
	_page: _waitPage
	_i:    1
	resources: [_paused & {_ns: "default"}]
	expect: phase: "succeeded"
}

"the analysis page's template reads the demo app's colour in staging": test.#ComponentRender & {
	_c:         _analysisPage.spec.components[1]
	definition: _defs + "analysis-template"
	context: {name: _c.name, namespace: _analysisPage.metadata.namespace}
	parameter: _c.properties
	expect: output: {
		kind: "AnalysisTemplate"
		spec: {
			args: [{name: "service"}]
			metrics: [{name: "color", count: 3, failureLimit: 0, successCondition: "result == \"yellow\"", provider: web: {url: "http://{{args.service}}.staging.svc:8080/color", jsonPath: "{$}"}}]
		}
	}
}

"the analysis page's step reads the template in the staging namespace": test.#WorkflowStepExec & _step & {
	_page: _analysisPage
	_i:    1
	mocks: "vela/kube": "#Read": {$returns: err: "not found"}
	expect: {
		phase:   "running"
		message: "Waiting for AnalysisTemplate serves-yellow in staging"
		calls: "vela/kube": "#Read": [{$params: {value: {kind: "AnalysisTemplate", metadata: {name: "serves-yellow", namespace: "staging"}}}}, ...]
	}
}

"the analysis page's cross-cluster step reads the template on staging": test.#WorkflowStepExec & _step & {
	_page: _analysisClustersPage
	_i:    1
	mocks: "vela/kube": "#Read": {$returns: err: "not found"}
	expect: {
		phase:   "running"
		message: "Waiting for AnalysisTemplate success-rate in default"
		calls: "vela/kube": "#Read": [{$params: {cluster: "staging", value: {kind: "AnalysisTemplate", metadata: name: "success-rate"}}}, ...]
	}
}
