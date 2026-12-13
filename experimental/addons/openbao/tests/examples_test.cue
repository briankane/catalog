// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_shopApi: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-api
	  namespace: shop
	spec:
	  components:
	    - name: shop-api
	      type: webservice
	      properties:
	        image: nginx:1.29-alpine
	        ports:
	          - port: 80
	      traits:
	        - type: openbao/v1alpha1/agent-inject
	          properties:
	            secrets:
	              - name: db
	                key: db
	"""#)

"the agent-inject page's first example renders": test.#TraitRender & {
	definition: _shopApi.spec.components[0].traits[0].type
	context: {name: _shopApi.spec.components[0].name, namespace: _shopApi.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop-api", spec: template: spec: containers: [{name: "shop-api", image: "nginx:1.29-alpine"}]}
	parameter: _shopApi.spec.components[0].traits[0].properties
	expect: output: spec: template: metadata: annotations: "vault.hashicorp.com/agent-inject-secret-db": "secret/data/apps/shop/db"
}

_shopWorker: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-worker
	  namespace: shop
	spec:
	  components:
	    - name: shop-worker
	      type: worker
	      properties:
	        image: busybox:1.37
	        cmd: ["sh", "-c", ". /vault/secrets/db.env && echo connected as $DB_USER && sleep 3600"]
	      traits:
	        - type: openbao/v1alpha1/agent-inject
	          properties:
	            initOnly: true
	            secrets:
	              - name: db.env
	                key: db
	                template: |
	                  {{- with secret "secret/data/apps/shop/db" -}}
	                  export DB_USER="{{ .Data.data.username }}"
	                  export DB_PASSWORD="{{ .Data.data.password }}"
	                  {{- end }}
	"""#)

"the agent-inject page's template example renders": test.#TraitRender & {
	definition: _shopWorker.spec.components[0].traits[0].type
	context: {name: _shopWorker.spec.components[0].name, namespace: _shopWorker.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "shop-worker", spec: template: spec: containers: [{name: "shop-worker", image: "busybox:1.37"}]}
	parameter: _shopWorker.spec.components[0].traits[0].properties
	expect: output: spec: template: metadata: annotations: {
		"vault.hashicorp.com/agent-pre-populate-only":         "true"
		"vault.hashicorp.com/agent-inject-secret-db.env":      "secret/data/apps/shop/db"
		"vault.hashicorp.com/agent-inject-template-db.env":    =~"^\\{\\{- with secret \"secret/data/apps/shop/db\" -\\}\\}\nexport DB_USER="
	}
}
