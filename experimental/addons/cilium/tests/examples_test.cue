// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

// docs/definitions/cilium-v1alpha1-network-policy.md
_npPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: frontend
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: cilium/v1alpha1/network-policy
	          properties:
	            egress:
	              - to:
	                  components: [api]
	                ports:
	                  - port: 9898
	              - to:
	                  fqdns:
	                    - name: kubevela.io
	                ports:
	                  - port: 443
	    - name: api
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.9.2
	        ports:
	          - port: 9898
	            expose: true
	      traits:
	        - type: cilium/v1alpha1/network-policy
	          properties:
	            ingress:
	              - from:
	                  components: [frontend]
	                ports:
	                  - port: 9898
	                http:
	                  - method: GET
	                    path: /api/.*
	            egress:
	              - to:
	                  components: [redis]
	                ports:
	                  - port: 6379
	    - name: redis
	      type: webservice
	      properties:
	        image: redis:7.4-alpine
	        ports:
	          - port: 6379
	            expose: true
	      traits:
	        - type: cilium/v1alpha1/network-policy
	          properties:
	            ingress:
	              - from:
	                  components: [api]
	                ports:
	                  - port: 6379
	"""#)

// docs/definitions/cilium-v1alpha1-cluster-policy.md
_cpPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: baselines
	  namespace: platform
	spec:
	  components:
	    - name: restricted-zone
	      type: cilium/v1alpha1/cluster-policy
	      properties:
	        namespaces:
	          labels:
	            policy: restricted
	        ingress:
	          - from:
	              namespaceLabels:
	                policy: restricted
	        egress:
	          - to:
	              namespaceLabels:
	                policy: restricted
	          - to:
	              entities: [world]
	            ports:
	              - port: 443
	"""#)

_trait: {
	_page: _
	_comp: string
	let C = [for c in _page.spec.components if c.name == _comp {c}][0]
	let T = [for t in C.traits if t.type == "cilium/v1alpha1/network-policy" {t}][0]
	definition: "cilium/v1alpha1/network-policy"
	context: {name: C.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: C.name, spec: template: spec: containers: [{name: C.name, image: C.properties.image}]}
	parameter: *T.properties | {}
}

_of: {
	c: string
	out: {"app.oam.dev/name": "shop", "app.oam.dev/component": c}
}

_dns: {
	toEndpoints: [{matchLabels: {"k8s:io.kubernetes.pod.namespace": "kube-system", "k8s:k8s-app": "kube-dns"} @exact()}] @exact()
	toPorts: [{
		ports: [{port: "53", protocol: "ANY"}] @exact()
		rules: {dns: [{matchPattern: "*"}] @exact()} @exact()
	}] @exact()
}

"the network-policy page's front end reaches the API and kubevela.io, and DNS": test.#TraitRender & _trait & {
	_page: _npPage
	_comp: "frontend"
	expect: outputs: "network-policy": spec: {
		endpointSelector: {matchLabels: (_of & {c: "frontend"}).out @exact()} @exact()
		ingress?: _|_
		egress: [{
			toEndpoints: [{matchLabels: (_of & {c: "api"}).out @exact()}] @exact()
			toPorts: [{ports: [{port: "9898", protocol: "TCP"}] @exact()}] @exact()
		}, {
			toFQDNs: [{matchName: "kubevela.io"}] @exact()
			toPorts: [{ports: [{port: "443", protocol: "TCP"}] @exact()}] @exact()
		}, _dns] @exact()
	} @exact()
}

"the network-policy page's API takes GETs on /api from the front end, and reaches Redis": test.#TraitRender & _trait & {
	_page: _npPage
	_comp: "api"
	expect: outputs: "network-policy": spec: {
		endpointSelector: {matchLabels: (_of & {c: "api"}).out @exact()} @exact()
		ingress: [{
			fromEndpoints: [{matchLabels: (_of & {c: "frontend"}).out @exact()}] @exact()
			toPorts: [{
				ports: [{port: "9898", protocol: "TCP"}] @exact()
				rules: {http: [{method: "GET", path: "/api/.*"}] @exact()} @exact()
			}] @exact()
		}] @exact()
		egress: [{
			toEndpoints: [{matchLabels: (_of & {c: "redis"}).out @exact()}] @exact()
			toPorts: [{ports: [{port: "6379", protocol: "TCP"}] @exact()}] @exact()
		}, _dns] @exact()
	} @exact()
}

"the network-policy page's Redis takes the API alone": test.#TraitRender & _trait & {
	_page: _npPage
	_comp: "redis"
	expect: outputs: "network-policy": spec: {
		endpointSelector: {matchLabels: (_of & {c: "redis"}).out @exact()} @exact()
		ingress: [{
			fromEndpoints: [{matchLabels: (_of & {c: "api"}).out @exact()}] @exact()
			toPorts: [{ports: [{port: "6379", protocol: "TCP"}] @exact()}] @exact()
		}] @exact()
		egress?: _|_
	} @exact()
}

"the cluster-policy page's restricted zone": test.#ComponentRender & {
	let C = _cpPage.spec.components[0]
	definition: C.type
	context: {name: C.name, namespace: _cpPage.metadata.namespace, appName: _cpPage.metadata.name}
	parameter: C.properties
	expect: output: {
		kind: "CiliumClusterwideNetworkPolicy"
		metadata: name: "restricted-zone"
		spec: {
			endpointSelector: {
				matchLabels: {"k8s:io.cilium.k8s.namespace.labels.policy": "restricted"} @exact()
				matchExpressions: [{key: "k8s:io.kubernetes.pod.namespace", operator: "NotIn", values: ["kube-system", "vela-system"]}] @exact()
			} @exact()
			ingress: [{fromEndpoints: [{matchLabels: {"k8s:io.cilium.k8s.namespace.labels.policy": "restricted"} @exact()}] @exact()}] @exact()
			egress: [
				{toEndpoints: [{matchLabels: {"k8s:io.cilium.k8s.namespace.labels.policy": "restricted"} @exact()}] @exact()},
				{
					toEntities: ["world"]
					toPorts: [{ports: [{port: "443", protocol: "TCP"}] @exact()}] @exact()
				},
				_dns,
			] @exact()
		} @exact()
	}
}
