// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/yaml"
	"strings"
	"vela/test"
)

_preheatPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: vela-system
	spec:
	  components:
	    - name: api
	      type: webservice
	      properties:
	        image: ghcr.io/acme/shop-api:2.3.0
	  workflow:
	    steps:
	      - name: preheat
	        type: dragonfly/v1alpha1/preheat
	        properties:
	          images:
	            - ghcr.io/acme/shop-api:2.3.0
	          scope: all-peers
	      - name: deploy
	        type: deploy
	"""#)

_preheatImagesPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: vela-system
	spec:
	  components:
	    - name: api
	      type: webservice
	      properties:
	        image: ghcr.io/acme/shop-api:2.3.0
	      traits:
	        - type: dragonfly/v1alpha1/preheat-images
	          properties:
	            scope: all-peers
	"""#)

"preheat page: the shop image to every node, ahead of the deploy": test.#WorkflowStepExec & {
	_s:         _preheatPage.spec.workflow.steps[0]
	definition: _s.type
	context: namespace: _preheatPage.metadata.namespace
	parameter: _s.properties
	expect: {
		phase: "running"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {name: "preheat-\(strings.SliceRunes(hex.Encode(sha256.Sum256("vela-system/test-step/test-step-id")), 0, 10))", namespace: "vela-system"}
			spec: template: spec: containers: [{env: [{}, {value: "{\"type\":\"preheat\",\"args\":{\"type\":\"image\",\"url\":\"https://ghcr.io/v2/acme/shop-api/manifests/2.3.0\",\"scope\":\"all_peers\"}}"}, {}, {}]}]
		}]
	}
}

"preheat-images page: the webservice's image to every node, before the component": test.#TraitRender & {
	_c:         _preheatImagesPage.spec.components[0]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: _preheatImagesPage.metadata.namespace}
	parameter: _c.traits[0].properties
	// webservice is not in this repo, so the Deployment it renders stands in for it.
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name, spec: template: spec: containers: [{name: _c.name, image: _c.properties.image}]}
	expect: outputs: preheat: spec: template: spec: containers: [{env: [{}, {value: "{\"type\":\"preheat\",\"args\":{\"type\":\"image\",\"url\":\"https://ghcr.io/v2/acme/shop-api/manifests/2.3.0\",\"scope\":\"all_peers\"}}"}, {}, {}]}]
}
