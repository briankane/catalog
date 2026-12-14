// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

// docs/definitions/linkerd-v1alpha1-mesh.md
_meshPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: books
	  namespace: books
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        cmd: [./podinfo, --backend-url=http://api:9898/echo]
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: service-account
	          properties:
	            name: web
	            create: true
	        - type: linkerd/v1alpha1/mesh
	    - name: api
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: linkerd/v1alpha1/mesh
	          properties:
	            proxyResources:
	              requests:
	                cpu: 10m
	                memory: 20Mi
	"""#)

// docs/definitions/linkerd-v1alpha1-authorization.md
_authzPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: books
	  namespace: books
	spec:
	  components:
	    - name: api
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: linkerd/v1alpha1/mesh
	        - type: linkerd/v1alpha1/authorization
	          properties:
	            ports:
	              - port: 9898
	                protocol: HTTP/1
	                allow:
	                  serviceAccounts:
	                    - name: web
	                rateLimit:
	                  total: 20
	"""#)

// docs/definitions/linkerd-v1alpha1-authorization.md
_authzNetworksPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: books
	  namespace: books
	spec:
	  components:
	    - name: api
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	          - port: 9797
	      traits:
	        - type: linkerd/v1alpha1/mesh
	        - type: linkerd/v1alpha1/authorization
	          properties:
	            ports:
	              - port: 9898
	                allow:
	                  namespaces: [books]
	              - port: 9797
	                allow:
	                  serviceAccounts:
	                    - name: prometheus
	                      namespace: monitoring
	                  networks: [10.0.0.0/8]
	"""#)

// docs/definitions/linkerd-v1alpha1-authorization.md
_authzRayPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: predict
	  namespace: ml
	spec:
	  components:
	    - name: predict
	      type: kuberay/v1alpha1/ray-service
	      properties:
	        applications:
	          - name: predict
	            importPath: serve_app:app
	            routePrefix: /predict
	        cluster:
	          workerGroups:
	            - name: cpu
	              replicas: 1
	      traits:
	        - type: linkerd/v1alpha1/mesh
	        - type: linkerd/v1alpha1/authorization
	          properties:
	            ports:
	              - port: 8000
	                protocol: HTTP/1
	                allow:
	                  serviceAccounts:
	                    - name: edge-nginx
	                      namespace: edge
	                openPaths:
	                  - path: /-/healthz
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

"the mesh page's web joins the mesh": test.#TraitRender & _trait & {
	_page: _meshPage
	_comp: "web"
	_type: "linkerd/v1alpha1/mesh"
	expect: output: spec: template: metadata: annotations: {"linkerd.io/inject": "enabled"} @exact()
}

"the mesh page's api joins with a smaller proxy": test.#TraitRender & _trait & {
	_page: _meshPage
	_comp: "api"
	_type: "linkerd/v1alpha1/mesh"
	expect: output: spec: template: metadata: annotations: {
		"linkerd.io/inject":                      "enabled"
		"config.linkerd.io/proxy-cpu-request":    "10m"
		"config.linkerd.io/proxy-memory-request": "20Mi"
	} @exact()
}

"the authorization page lets web call the API, rate limited": test.#TraitRender & _trait & {
	_page: _authzPage
	_comp: "api"
	_type: "linkerd/v1alpha1/authorization"
	expect: outputs: {
		"server-9898": spec: {port: 9898, proxyProtocol: "HTTP/1", accessPolicy: "deny"}
		"identities-9898": spec: identityRefs: [{kind: "ServiceAccount", name: "web", namespace: "books"}] @exact()
		"allow-identities-9898": spec: targetRef: name: "api-9898"
		"rate-limit-9898": spec: {total: {requestsPerSecond: 20} @exact(), identity?: _|_}
		"allow-networks-9898"?: _|_
	}
}

"the authorization page's metrics port takes prometheus or the network": test.#TraitRender & _trait & {
	_page: _authzNetworksPage
	_comp: "api"
	_type: "linkerd/v1alpha1/authorization"
	expect: outputs: {
		"identities-9898": spec: identityRefs: [{kind: "Namespace", name: "books"}] @exact()
		"identities-9797": spec: identityRefs: [{kind: "ServiceAccount", name: "prometheus", namespace: "monitoring"}] @exact()
		"networks-9797": spec: networks: [{cidr: "10.0.0.0/8"}] @exact()
		"allow-networks-9797": spec: requiredAuthenticationRefs: [{kind: "NetworkAuthentication", name: "api-9797-networks"}]
	}
}

// The ray-service component's RayService, as the kuberay definitions lay out its head and worker groups.
_rayTrait: {
	_page: _
	_comp: string
	_type: string
	let C = [for c in _page.spec.components if c.name == _comp {c}][0]
	let T = [for t in C.traits if t.type == _type {t}][0]
	let Pod = {metadata: labels: "app.oam.dev/component": C.name}
	definition: _type
	context: {name: C.name, namespace: _page.metadata.namespace}
	workload: {
		apiVersion: "ray.io/v1"
		kind:       "RayService"
		metadata: name: C.name
		spec: rayClusterConfig: {
			headGroupSpec: template: Pod & {spec: containers: [{name: "ray-head", image: "rayproject/ray:2.61.0"}]}
			workerGroupSpecs: [for g in C.properties.cluster.workerGroups {
				groupName: g.name
				replicas:  g.replicas
				template: Pod & {spec: containers: [{name: "ray-worker", image: "rayproject/ray:2.61.0"}]}
			}]
		}
	}
	parameter: *T.properties | {}
}

"the authorization page's RayService meshes its head and its worker group": test.#TraitRender & _rayTrait & {
	_page: _authzRayPage
	_comp: "predict"
	_type: "linkerd/v1alpha1/mesh"
	expect: output: spec: rayClusterConfig: {
		headGroupSpec: template: metadata: annotations: {"linkerd.io/inject": "enabled"} @exact()
		workerGroupSpecs: [{groupName: "cpu", replicas: 1, template: metadata: annotations: {"linkerd.io/inject": "enabled"} @exact()}]
	}
}

"the authorization page's RayService takes the Gateway's NGINX, and anyone on Serve's health check": test.#TraitRender & _rayTrait & {
	_page: _authzRayPage
	_comp: "predict"
	_type: "linkerd/v1alpha1/authorization"
	expect: outputs: {
		"server-8000": spec: {port: 8000, proxyProtocol: "HTTP/1", accessPolicy: "deny", podSelector: matchLabels: "app.oam.dev/component": "predict"}
		"identities-8000": spec: identityRefs: [{kind: "ServiceAccount", name: "edge-nginx", namespace: "edge"}] @exact()
		"open-route-8000": spec: rules: [{matches: [{path: {type: "Exact", value: "/-/healthz"}}]}]
		"rest-route-8000": metadata: name: "predict-8000-rest"
		"allow-open-8000": spec: targetRef: {kind: "HTTPRoute", name: "predict-8000-open"}
	}
}
