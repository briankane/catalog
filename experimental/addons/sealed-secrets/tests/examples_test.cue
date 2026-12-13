// Each case renders the YAML its docs page shows, character for character: change the two together. The guide's
// first Application is the component page's first example.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_secretPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: db-credentials
	      type: sealed-secrets/v1alpha1/secret
	      properties:
	        encryptedData:
	          username: AgBy3i4OJSWK+PiTySYZZA9rO43cGDEq7xh2KsdgPLvYXfBK0Ywh35DuoqKSwWt2tnpkIdJ6ex0Nvar1F3mQhbEkLM5nDlqYCt7u
	          password: AgAWx8Ij3FcqU5rKzpH1lXuoFQ6YyjaIBvtR8tq0g2fzWdN4cKb2Pvwy+eHr7Jm9aDs1o5iLtUZQXyM0O3n6gVhEkR0pTqCs
	    - name: storefront
	      type: webservice
	      properties:
	        image: nginx:1.27-alpine
	        env:
	          - name: DB_PASSWORD
	            valueFrom:
	              secretKeyRef:
	                name: db-credentials
	                key: password
	"""#)

_secretPageWide: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-db
	  namespace: shop
	spec:
	  components:
	    - name: orders-db
	      type: sealed-secrets/v1alpha1/secret
	      properties:
	        secretName: orders-db-url
	        scope: namespace-wide
	        encryptedData:
	          username: AgCk8yR2mN4pQ7sT1vX3zB5dF7hJ9lL2nP4rT6vX8zB0dF2hJ4lN6pR8tV0xZ2bD4fH6jL8nP0rT2vX4zB6dF8hJ0lN2pR4t
	          password: AgDm3xQ9wE5rT1yU7iO3pA9sD5fG1hJ7kL3zX9cV5bN1mQ7wE3rT9yU5iO1pA7sD3fG9hJ5kL1zX7cV3bN9mQ5wE1rT7yU3
	        templateData:
	          url: postgres://{{ .username }}:{{ .password }}@orders-db.shop:5432/orders
	        labels:
	          team: orders
	        keepSecret: true
	"""#)

_guideFleet: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: fleet-api
	  namespace: shop
	spec:
	  components:
	    - name: api-token
	      type: sealed-secrets/v1alpha1/secret
	      properties:
	        encryptedData:
	          token: AgA1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8S9t0U1v2W3x4Y5z6A7b8C9d0E1f2G3h4I5j6K7l8M9n0O1p2Q3r4S5t6U7v8
	  policies:
	    - name: on-local
	      type: topology
	      properties:
	        clusters: ["local"]
	    - name: on-eu
	      type: topology
	      properties:
	        clusters: ["eu-west"]
	    - name: eu-token
	      type: override
	      properties:
	        components:
	          - name: api-token
	            properties:
	              encryptedData:
	                token: AgB9z8Y7x6W5v4U3t2S1r0Q9p8O7n6M5l4K3j2I1h0G9f8E7d6C5b4A3z2Y1x0W9v8U7t6S5r4Q3p2O1n0M9l8K7j6I5h4G3
	  workflow:
	    steps:
	      - name: deploy-local
	        type: deploy
	        properties:
	          policies: ["on-local"]
	      - name: deploy-eu
	        type: deploy
	        properties:
	          policies: ["on-eu", "eu-token"]
	"""#)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "../crates/sealed-secrets/v1alpha1/definitions/" + strings.TrimPrefix(_c.type, "sealed-secrets/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: *_c.properties | _
}

"the page's strict secret renders, for the webservice beside it to read": test.#ComponentRender & _comp & {
	_page: _secretPage
	expect: output: {
		kind: "SealedSecret"
		metadata: name: "db-credentials"
		spec: {
			encryptedData: {username: =~"^AgBy3i4", password: =~"^AgAWx8"} @exact()
			template: type: "Opaque"
		}
	}
}

"the page's namespace-wide secret builds a URL and keeps its Secret": test.#ComponentRender & _comp & {
	_page: _secretPageWide
	expect: output: {
		metadata: {
			name: "orders-db-url"
			annotations: "sealedsecrets.bitnami.com/namespace-wide": "true"
		}
		spec: template: {
			metadata: {
				labels: team: "orders"
				annotations: {
					"sealedsecrets.bitnami.com/namespace-wide":              "true"
					"sealedsecrets.bitnami.com/skip-set-owner-references": "true"
				} @exact()
			}
			data: url: "postgres://{{ .username }}:{{ .password }}@orders-db.shop:5432/orders"
		}
	}
}

"the guide's fleet secret renders on the hub with its own value": test.#ComponentRender & _comp & {
	_page: _guideFleet
	expect: output: {
		metadata: name: "api-token"
		spec: encryptedData: {token: =~"^AgA1b2C3"} @exact()
	}
}

"the guide's fleet secret renders on eu-west with the override's value": test.#ComponentRender & _comp & {
	_page:     _guideFleet
	parameter: _guideFleet.spec.policies[2].properties.components[0].properties
	expect: output: spec: encryptedData: {token: =~"^AgB9z8Y7"} @exact()
}
