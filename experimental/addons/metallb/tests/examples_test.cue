// Each case renders the YAML its docs page shows, character for character: change the two together. The guide shows
// the same lb-pools and shop Applications.

import (
	"encoding/yaml"
	"vela/test"
)

_poolsPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: lb-pools
	  namespace: vela-system
	spec:
	  components:
	    - name: lb-pools
	      type: metallb/v1alpha1/address-pool
	      properties:
	        addresses:
	          - 192.168.10.240-192.168.10.247
	"""#)

_teamPoolPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: team-pool
	  namespace: default
	spec:
	  components:
	    - name: team-a
	      type: metallb/v1alpha1/address-pool
	      properties:
	        addresses:
	          - 192.168.10.248/29
	        autoAssign: false
	        allocation:
	          namespaces:
	            - team-a
	"""#)

_edgeBgpPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: edge-bgp
	  namespace: vela-system
	spec:
	  components:
	    - name: tor-a
	      type: metallb/v1alpha1/bgp-peer
	      properties:
	        myASN: 64500
	        peerASN: 64501
	        peerAddress: 10.0.0.1
	        bfd:
	          receiveInterval: 300
	          transmitInterval: 300
	    - name: edge-bgp
	      type: metallb/v1alpha1/address-pool
	      properties:
	        addresses:
	          - 203.0.113.0/28
	        announce: bgp
	        bgp:
	          peers:
	            - tor-a
	"""#)

_shopPage: yaml.Unmarshal(#"""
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
	        image: stefanprodan/podinfo:6.7.1
	        ports:
	          - port: 9898
	      traits:
	        - type: metallb/v1alpha1/load-balancer
	          properties:
	            pool: lb-pools
	            ips:
	              - 192.168.10.240
	            externalTrafficPolicy: Local
	            ports:
	              - port: 80
	                targetPort: 9898
	    - name: checkout
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.7.1
	        ports:
	          - port: 9898
	      traits:
	        - type: metallb/v1alpha1/load-balancer
	          properties:
	            pool: lb-pools
	            ips:
	              - 192.168.10.241
	            sharedIP: shop-edge
	            ports:
	              - port: 443
	                targetPort: 9898
	    - name: payments
	      type: webservice
	      properties:
	        image: stefanprodan/podinfo:6.7.1
	        ports:
	          - port: 9898
	      traits:
	        - type: metallb/v1alpha1/load-balancer
	          properties:
	            pool: lb-pools
	            ips:
	              - 192.168.10.241
	            sharedIP: shop-edge
	            ports:
	              - port: 8443
	                targetPort: 9898
	"""#)

// Component _ci of a page, rendered by its own definition.
_component: {
	_page: _
	_ci:   *0 | int
	_c:    _page.spec.components[_ci]
	definition: _c.type
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	parameter: _c.properties
}

// The load-balancer trait of component _ci of a page, on a Deployment named for it.
_trait: {
	_page: _
	_ci:   *0 | int
	_c:    _page.spec.components[_ci]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name, spec: template: spec: containers: [{name: _c.name, image: _c.properties.image}]}
	parameter: _c.traits[0].properties
}

"the platform's L2 pool goes to metallb-system from vela-system": test.#ComponentRender & _component & {
	_page: _poolsPage
	expect: {
		output: {kind: "IPAddressPool", metadata: {name: "lb-pools", namespace: "metallb-system"}, spec: addresses: ["192.168.10.240-192.168.10.247"]}
		outputs: l2: {kind: "L2Advertisement", spec: ipAddressPools: ["lb-pools"]}
	}
}

"the team's pool is kept for Services that ask, in team-a": test.#ComponentRender & _component & {
	_page: _teamPoolPage
	expect: output: spec: {
		autoAssign: false
		serviceAllocation: {namespaces: ["team-a"]} @exact()
	}
}

"the edge router, with a BFD profile": test.#ComponentRender & _component & {
	_page: _edgeBgpPage
	expect: {
		output: {kind: "BGPPeer", metadata: namespace: "metallb-system", spec: {myASN: 64500, peerASN: 64501, peerAddress: "10.0.0.1", bfdProfile: "tor-a-bfd"}}
		outputs: bfd: spec: {receiveInterval: 300, transmitInterval: 300} @exact()
	}
}

"the edge pool, announced over BGP to tor-a alone": test.#ComponentRender & _component & {
	_page: _edgeBgpPage
	_ci:   1
	expect: outputs: {
		bgp: spec: {ipAddressPools: ["edge-bgp"], peers: ["tor-a"]} @exact()
		l2?: _|_
	}
}

"the storefront on a fixed address, keeping clients' addresses": test.#TraitRender & _trait & {
	_page: _shopPage
	expect: outputs: service: {
		metadata: {name: "storefront-lb", annotations: {"metallb.io/address-pool": "lb-pools", "metallb.io/loadBalancerIPs": "192.168.10.240"} @exact()}
		spec: {externalTrafficPolicy: "Local", ports: [{port: 80, targetPort: 9898}]}
	}
}

"checkout and payments share one address under one key": test.#TraitRender & _trait & {
	_page: _shopPage
	_ci:   1
	expect: outputs: service: {
		metadata: annotations: {"metallb.io/address-pool": "lb-pools", "metallb.io/loadBalancerIPs": "192.168.10.241", "metallb.io/allow-shared-ip": "shop-edge"} @exact()
		spec: {externalTrafficPolicy: "Cluster", ports: [{port: 443}]}
	}
}

"payments takes the shared address on its own port": test.#TraitRender & _trait & {
	_page: _shopPage
	_ci:   2
	expect: outputs: service: {
		metadata: annotations: "metallb.io/allow-shared-ip": "shop-edge"
		spec: ports: [{port: 8443, targetPort: 9898}]
	}
}
