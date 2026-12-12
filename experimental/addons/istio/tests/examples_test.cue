// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

// docs/definitions/istio-v1alpha1-authorization-policy.md
_apPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: backend
	  namespace: shop
	spec:
	  components:
	    - name: backend
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	      traits:
	        - type: istio/v1alpha1/mesh
	        - type: istio/v1alpha1/authorization-policy
	          properties:
	            rules:
	              - from:
	                  serviceAccounts:
	                    - name: web
	                to:
	                  ports: [8080]
	"""#)

// docs/definitions/istio-v1alpha1-authorization-policy.md
_apWaypointPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: catalog
	  namespace: shop
	spec:
	  components:
	    - name: shop-waypoint
	      type: istio/v1alpha1/waypoint
	    - name: catalog
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: istio/v1alpha1/mesh
	          properties:
	            waypoint: shop-waypoint
	        - type: istio/v1alpha1/authorization-policy
	          properties:
	            at: waypoint
	            rules:
	              - from:
	                  namespaces: [shop]
	                to:
	                  methods: [GET]
	                  paths: [/api/*]
	"""#)

// docs/definitions/istio-v1alpha1-mesh.md
_meshPage: yaml.Unmarshal(#"""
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
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: istio/v1alpha1/mesh
	          properties:
	            waypoint: shop-waypoint
	"""#)

// docs/definitions/istio-v1alpha1-mesh.md
_meshSidecarPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: orders
	spec:
	  components:
	    - name: orders
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	      traits:
	        - type: istio/v1alpha1/mesh
	          properties:
	            mode: sidecar
	            revision: canary
	            holdApplicationUntilProxyStarts: true
	            excludeOutboundPorts: [5432]
	"""#)

// docs/definitions/istio-v1alpha1-peer-authentication.md
_paPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-mtls
	  namespace: shop
	spec:
	  components:
	    - name: shop-mtls
	      type: istio/v1alpha1/peer-authentication
	    - name: web-mtls
	      type: istio/v1alpha1/peer-authentication
	      properties:
	        selector:
	          app.oam.dev/component: web
	        mode: STRICT
	        ports:
	          - port: 9898
	            mode: PERMISSIVE
	"""#)

// docs/definitions/istio-v1alpha1-waypoint.md
_wpPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-waypoint
	  namespace: shop
	spec:
	  components:
	    - name: shop-waypoint
	      type: istio/v1alpha1/waypoint
	"""#)
_trait: {
	_page: _
	_comp: string
	_type: string
	let C = [for c in _page.spec.components if c.name == _comp {c}][0]
	let T = [for t in C.traits if t.type == _type {t}][0]
	definition: _type
	context: {name: C.name, namespace: _page.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: C.name, spec: template: spec: containers: [{name: C.name, image: C.properties.image}]}
	parameter: *T.properties | {}
}

_component: {
	_page: _
	_comp: string
	let C = [for c in _page.spec.components if c.name == _comp {c}][0]
	definition: C.type
	context: {name: C.name, namespace: _page.metadata.namespace}
	parameter: *C.properties | {}
}

"the mesh page's web joins the ambient mesh through its waypoint": test.#TraitRender & _trait & {
	_page: _meshPage
	_comp: "web"
	_type: "istio/v1alpha1/mesh"
	expect: output: spec: template: metadata: {
		labels: {"istio.io/dataplane-mode": "ambient", "istio.io/use-waypoint": "shop-waypoint"} @exact()
	}
}

"the mesh page's orders gets a canary sidecar, held for it, with Postgres outside": test.#TraitRender & _trait & {
	_page: _meshSidecarPage
	_comp: "orders"
	_type: "istio/v1alpha1/mesh"
	expect: output: spec: template: metadata: {
		labels: {"sidecar.istio.io/inject": "true", "istio.io/rev": "canary"} @exact()
		annotations: {
			"traffic.sidecar.istio.io/excludeOutboundPorts": "5432"
			"proxy.istio.io/config":                         "{\"holdApplicationUntilProxyStarts\":true}"
		} @exact()
	}
}

"the peer-authentication page's namespace default is STRICT": test.#ComponentRender & _component & {
	_page: _paPage
	_comp: "shop-mtls"
	expect: output: {
		spec: {mtls: {mode: "STRICT"} @exact()} @exact()
	}
}

"the peer-authentication page's web takes plaintext on 9898 alone": test.#ComponentRender & _component & {
	_page: _paPage
	_comp: "web-mtls"
	expect: output: {
		spec: {
			selector: {
				matchLabels: {"app.oam.dev/component": "web"} @exact()
			}
			mtls: mode: "STRICT"
			portLevelMtls: {"9898": {mode: "PERMISSIVE"}} @exact()
		} @exact()
	}
}

"the authorization-policy page lets web reach the backend on 8080": test.#TraitRender & _trait & {
	_page: _apPage
	_comp: "backend"
	_type: "istio/v1alpha1/authorization-policy"
	expect: outputs: "authorization-policy": {
		spec: {
			selector: {
				matchLabels: {"app.oam.dev/component": "backend"} @exact()
			}
			action: "ALLOW"
			rules: [{
				from: [{source: {principals: ["*/ns/shop/sa/web"]} @exact()}] @exact()
				to: [{operation: {ports: ["8080"]} @exact()}] @exact()
			}] @exact()
		} @exact()
	}
}

"the authorization-policy page's HTTP rules go to the catalog's Service at the waypoint": test.#TraitRender & _trait & {
	_page: _apWaypointPage
	_comp: "catalog"
	_type: "istio/v1alpha1/authorization-policy"
	expect: outputs: "authorization-policy": {
		spec: {
			targetRefs: [{kind: "Service", group: "", name: "catalog"}] @exact()
			action: "ALLOW"
			rules: [{
				from: [{source: {namespaces: ["shop"]} @exact()}] @exact()
				to: [{operation: {methods: ["GET"], paths: ["/api/*"]} @exact()}] @exact()
			}] @exact()
		} @exact()
	}
}

"the authorization-policy page's waypoint and mesh trait render": test.#TraitRender & _trait & {
	_page: _apWaypointPage
	_comp: "catalog"
	_type: "istio/v1alpha1/mesh"
	expect: output: spec: template: metadata: {
		labels: {"istio.io/dataplane-mode": "ambient", "istio.io/use-waypoint": "shop-waypoint"} @exact()
	}
}

"the waypoint page's waypoint takes the namespace's service traffic": test.#ComponentRender & _component & {
	_page: _wpPage
	_comp: "shop-waypoint"
	expect: output: {
		kind: "Gateway"
		metadata: labels: {"istio.io/waypoint-for": "service", "istio.io/rev": "default"}
		spec: gatewayClassName: "istio-waypoint"
	}
}
