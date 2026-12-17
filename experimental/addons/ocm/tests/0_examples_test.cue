// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_placementPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: edge
	      type: ocm/v1alpha1/placement
	      properties:
	        clusterSets: [global]
	        numberOfClusters: 2
	        labels:
	          tier: edge
	        prioritizers:
	          - builtIn: Spread
	    - name: web
	      type: webservice
	      properties:
	        image: nginx:1.29
	  workflow:
	    steps:
	      - name: place
	        type: apply-component
	        properties:
	          component: edge
	      - name: deploy
	        type: ocm/v1alpha1/deploy
	        properties:
	          placement: edge
	          components: [web]
	"""#)

_deployPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: edge
	      type: ocm/v1alpha1/placement
	      properties:
	        labels:
	          tier: edge
	    - name: web
	      type: webservice
	      properties:
	        image: nginx:1.29
	  policies:
	    - name: small
	      type: override
	      properties:
	        components:
	          - name: web
	            traits:
	              - type: scaler
	                properties:
	                  replicas: 1
	  workflow:
	    steps:
	      - name: place
	        type: apply-component
	        properties:
	          component: edge
	      - name: deploy
	        type: ocm/v1alpha1/deploy
	        properties:
	          placement: edge
	          components: [web]
	          policies: [small]
	"""#)

_decisionPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: chosen
	      type: ocm/v1alpha1/placement-decision
	      properties:
	        placement: edge
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: nginx:1.29
	  workflow:
	    steps:
	      - name: per-cluster
	        type: step-group
	        forEach:
	          items: '$(source.chosen.clusters)'
	        subSteps:
	          - name: deploy
	            type: apply-component
	            properties:
	              component: web
	              cluster: '$(each.item)'
	"""#)

_ready: {
	"vela/multicluster": "#Deploy": [{$returns: {}}]
	"vela/kube": {
		"#Read": [
			{$params: value: kind: "Placement", $returns: value: {kind: "Placement", status: conditions: [{type: "PlacementSatisfied", status: "True", reason: "AllDecisionsScheduled", message: ""}]}},
			{$params: value: kind: "ClusterGateway", $returns: value: {kind: "ClusterGateway"}},
		]
		"#List": [{$params: resource: kind: "PlacementDecision", $returns: values: items: [{status: decisions: [{clusterName: "s1", reason: ""}, {clusterName: "s2", reason: ""}]}]}]
	}
}

"the placement page's component chooses two edge clusters, spread": test.#ComponentRender & {
	definition: "ocm/v1alpha1/placement"
	context: {name: "edge", namespace: "shop"}
	parameter: _placementPage.spec.components[0].properties
	expect: output: spec: {
		clusterSets: ["global"]
		numberOfClusters: 2
		predicates: [{requiredClusterSelector: labelSelector: matchLabels: tier: "edge"}]
		prioritizerPolicy: configurations: [{scoreCoordinate: builtIn: "Spread", weight: 1}]
	}
}

"the placement page's deploy step": test.#WorkflowStepExec & {
	definition: "ocm/v1alpha1/deploy"
	context: {appName: "shop", namespace: "shop"}
	parameter: _placementPage.spec.workflow.steps[1].properties
	mocks: _ready
	expect: {phase: "succeeded", message: "Deployed web to s1, s2, chosen by Placement edge"}
}

"the deploy page's step, with its override policy": test.#WorkflowStepExec & {
	definition: "ocm/v1alpha1/deploy"
	context: {appName: "shop", namespace: "shop"}
	parameter: _deployPage.spec.workflow.steps[1].properties
	mocks: _ready
	expect: calls: "vela/multicluster": "#Deploy": [{$params: {policies: ["small"], inlinePolicies: [{properties: selector: ["web"]}, {properties: clusters: ["s1", "s2"]}]}}]
}

"the placement-decision page's source": test.#SourceExec & {
	definition: "ocm/v1alpha1/placement-decision"
	crds: ["crds/placementdecisions.yaml"]
	context: {name: "shop", namespace: "shop"}
	parameter: _decisionPage.spec.sources[0].properties
	resources: [{
		apiVersion: "cluster.open-cluster-management.io/v1beta1"
		kind:       "PlacementDecision"
		metadata: {name: "edge-decision-1", namespace: "shop", labels: "cluster.open-cluster-management.io/placement": "edge"}
		status: decisions: [{clusterName: "s2", reason: ""}, {clusterName: "s1", reason: ""}]
	}]
	expect: output: clusters: ["s1", "s2"]
}
