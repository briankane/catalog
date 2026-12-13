// Each case renders the YAML its docs page shows, character for character: change the two together. The
// gateway-api addon's http-route on the same component is that addon's to test.

import (
	"encoding/yaml"
	"vela/test"
)

_guidePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-users
	      type: nginx/v1alpha1/authentication
	      properties:
	        basic:
	          secret: shop-users
	    - name: shop
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: gateway-api/v1alpha1/http-route
	          properties:
	            gateway: edge
	            gatewayNamespace: gateway-infra
	            hostnames:
	              - shop.example.com
	            rules:
	              - path: /
	                port: 9898
	                extensionRefs:
	                  - group: gateway.nginx.org
	                    kind: AuthenticationFilter
	                    name: shop-users
	        - type: nginx/v1alpha1/rate-limit
	          properties:
	            rate: 10r/s
	            burst: 20
	            rejectCode: 429
	        - type: nginx/v1alpha1/route-settings
	          properties:
	            maxBodySize: 10m
	"""#)

_rateLimitPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: gateway-api/v1alpha1/http-route
	          properties:
	            gateway: edge
	            gatewayNamespace: gateway-infra
	            rules:
	              - path: /
	                port: 9898
	        - type: nginx/v1alpha1/rate-limit
	          properties:
	            rate: 10r/s
	            burst: 20
	            noDelay: true
	            rejectCode: 429
	"""#)

_ipAccessPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: admin
	  namespace: shop
	spec:
	  components:
	    - name: admin
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: gateway-api/v1alpha1/http-route
	          properties:
	            gateway: edge
	            gatewayNamespace: gateway-infra
	            hostnames:
	              - admin.example.com
	            rules:
	              - path: /
	                port: 9898
	        - type: nginx/v1alpha1/ip-access
	          properties:
	            allow:
	              - 198.51.100.0/24
	              - 203.0.113.7
	"""#)

_routeSettingsPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: gateway-api/v1alpha1/http-route
	          properties:
	            gateway: edge
	            gatewayNamespace: gateway-infra
	            rules:
	              - path: /
	                port: 9898
	        - type: nginx/v1alpha1/route-settings
	          properties:
	            maxBodySize: 50m
	            readTimeout: 120s
	"""#)

_authenticationPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: shop-users
	      type: nginx/v1alpha1/authentication
	      properties:
	        basic:
	          secret: shop-users
	          realm: Shop staff
	    - name: shop
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: gateway-api/v1alpha1/http-route
	          properties:
	            gateway: edge
	            gatewayNamespace: gateway-infra
	            rules:
	              - path: /
	                port: 9898
	                extensionRefs:
	                  - group: gateway.nginx.org
	                    kind: AuthenticationFilter
	                    name: shop-users
	"""#)

_apiKeyPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: catalog-api
	  namespace: shop
	spec:
	  components:
	    - name: catalog-keys
	      type: nginx/v1alpha1/authentication
	      properties:
	        apiKey:
	          secret: catalog-keys
	          sources:
	            - type: Header
	              name: X-API-Key
	            - type: Query
	              name: api_key
	"""#)

_movePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: legacy
	  namespace: shop
	spec:
	  components:
	    - name: legacy-users
	      type: nginx/v1alpha1/authentication
	      properties:
	        basic:
	          secret: shop-users
	          realm: Shop staff
	    - name: legacy
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: gateway
	          properties:
	            domain: legacy.example.com
	            http:
	              /: 9898
	            annotations:
	              nginx.ingress.kubernetes.io/limit-rps: "5"
	              nginx.ingress.kubernetes.io/auth-type: basic
	              nginx.ingress.kubernetes.io/auth-secret: shop-users
	              nginx.ingress.kubernetes.io/auth-realm: Shop staff
	        - type: gateway-api/v1alpha1/http-route
	          properties:
	            gateway: edge
	            gatewayNamespace: gateway-infra
	            hostnames:
	              - legacy.example.com
	            rules:
	              - path: /
	                port: 9898
	                extensionRefs:
	                  - group: gateway.nginx.org
	                    kind: AuthenticationFilter
	                    name: legacy-users
	        - type: nginx/v1alpha1/rate-limit
	          properties:
	            rate: 5r/s
	            burst: 25
	            noDelay: true
	"""#)

// A page's trait of the given type, on the component that carries it.
_trait: {
	_page: _
	_c:    _page.spec.components[_ci]
	_ci:   *0 | int
	_type: string
	_t: [for t in _c.traits if t.type == _type {t}][0]
	definition: _type
	context: {name: _c.name, namespace: _page.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name}
	parameter: _t.properties
}

// A page's component.
_component: {
	_page: _
	_ci:   *0 | int
	_c:    _page.spec.components[_ci]
	definition: _c.type
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: _c.properties
}

_target: {group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: string}

"the guide's shop asks for a password from shop-users": test.#ComponentRender & _component & {
	_page: _guidePage
	expect: output: {kind: "AuthenticationFilter", metadata: name: "shop-users", spec: {type: "Basic", basic: {secretRef: name: "shop-users", realm: "Restricted"}}}
}

"the guide's shop limits each client to 10 a second, bursts of 20": test.#TraitRender & _trait & {
	_page: _guidePage
	_ci:   1
	_type: "nginx/v1alpha1/rate-limit"
	expect: outputs: policy: spec: {
		targetRefs: [_target & {name: "shop"}] @exact()
		rateLimit: {local: rules: [{rate: "10r/s", burst: 20, key: "$binary_remote_addr"}] @exact(), rejectCode: 429}
	}
}

"the guide's shop takes uploads of up to 10 MB": test.#TraitRender & _trait & {
	_page: _guidePage
	_ci:   1
	_type: "nginx/v1alpha1/route-settings"
	expect: outputs: {client: spec: {targetRef: _target & {name: "shop"}, body: {maxSize: "10m"} @exact()}, proxy?: _|_}
}

"the rate-limit page's shop serves bursts of 20 at once, then 429": test.#TraitRender & _trait & {
	_page: _rateLimitPage
	_type: "nginx/v1alpha1/rate-limit"
	expect: outputs: policy: spec: rateLimit: {local: rules: [{rate: "10r/s", burst: 20, noDelay: true}], rejectCode: 429}
}

"the ip-access page lets only the office in": test.#TraitRender & _trait & {
	_page: _ipAccessPage
	_type: "nginx/v1alpha1/ip-access"
	expect: outputs: policy: spec: {
		targetRefs: [_target & {name: "admin"}] @exact()
		action: "Allow"
		rules: [{source: ipAddress: address: "198.51.100.0/24"}, {source: ipAddress: address: "203.0.113.7"}] @exact()
	}
}

"the route-settings page takes 50 MB uploads and waits two minutes": test.#TraitRender & _trait & {
	_page: _routeSettingsPage
	_type: "nginx/v1alpha1/route-settings"
	expect: outputs: {
		client: spec: body: {maxSize: "50m"} @exact()
		proxy: spec: timeout: {read: "120s"} @exact()
	}
}

"the authentication page's filter has its own realm": test.#ComponentRender & _component & {
	_page: _authenticationPage
	expect: output: spec: basic: {secretRef: name: "shop-users", realm: "Shop staff"}
}

"the authentication page's API keys come from a header or a query parameter": test.#ComponentRender & _component & {
	_page: _apiKeyPage
	expect: output: spec: {type: "APIKey", apiKey: {secretRef: name: "catalog-keys", sources: [{type: "Header", name: "X-API-Key"}, {type: "Query", name: "api_key"}] @exact()}}
}

"the move from ingress-nginx keeps the realm and the burst ingress-nginx allowed": test.#ComponentRender & _component & {
	_page: _movePage
	expect: output: spec: basic: {secretRef: name: "shop-users", realm: "Shop staff"}
}

"the move from ingress-nginx limits at 5 a second, bursts of 25 at once": test.#TraitRender & _trait & {
	_page: _movePage
	_ci:   1
	_type: "nginx/v1alpha1/rate-limit"
	expect: outputs: policy: spec: {targetRefs: [_target & {name: "legacy"}], rateLimit: local: rules: [{rate: "5r/s", burst: 25, noDelay: true}]}
}
