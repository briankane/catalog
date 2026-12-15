// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_bundleOrg: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: org-trust
	  namespace: platform
	spec:
	  components:
	    - name: org-roots
	      type: trust-manager/v1alpha1/bundle
	      properties:
	        defaultCAs: true
	        secrets:
	          - name: org-ca
	            key: ca.crt
	        namespaces:
	          matchLabels:
	            trust: org
	"""#)

_bundlePartner: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: partner-trust
	  namespace: platform
	spec:
	  components:
	    - name: partner-roots
	      type: trust-manager/v1alpha1/bundle
	      properties:
	        configMaps:
	          - selector:
	              matchLabels:
	                trust.example.com/partner: "true"
	            includeAllKeys: true
	        jks: {}
	"""#)

_trustShop: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: storefront
	      type: webservice
	      properties:
	        image: curlimages/curl:8.11.1
	        cmd: ["sleep", "infinity"]
	      traits:
	        - type: trust-manager/v1alpha1/trust
	          properties:
	            bundle: org-roots
	            env:
	              - SSL_CERT_FILE
	              - CURL_CA_BUNDLE
	"""#)

_trustNode: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: checkout
	  namespace: shop
	spec:
	  components:
	    - name: checkout
	      type: webservice
	      properties:
	        image: node:22-alpine
	        cmd: ["node", "-e", "setInterval(() => {}, 1000)"]
	      traits:
	        - type: trust-manager/v1alpha1/trust
	          properties:
	            bundle: org-roots
	            env:
	              - NODE_EXTRA_CA_CERTS
	            containers:
	              - checkout
	"""#)

_comp: {
	_page:      _
	_c:         _page.spec.components[0]
	definition: _c.type
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: *_c.properties | _
}

_trait: {
	_page:      _
	_c:         _page.spec.components[0]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: _page.metadata.namespace}
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: _c.name
		spec: template: spec: containers: [{name: _c.name, image: _c.properties.image}]
	}
	parameter: *_c.traits[0].properties | _
}

"the page's org bundle takes the CA's root and the public roots, into labelled namespaces": test.#ComponentRender & _comp & {
	_page: _bundleOrg
	expect: output: {
		kind: "Bundle"
		metadata: name: "org-roots"
		spec: {
			sources: [{useDefaultCAs: true}, {secret: {name: "org-ca", key: "ca.crt"}}] @exact()
			target: {configMap: key: "trust-bundle.pem", namespaceSelector: matchLabels: trust: "org"}
		}
	}
}

"the page's partner bundle takes every labelled ConfigMap, with a JKS copy": test.#ComponentRender & _comp & {
	_page: _bundlePartner
	expect: output: spec: {
		sources: [{configMap: {selector: matchLabels: "trust.example.com/partner": "true", includeAllKeys: true}}] @exact()
		target: {
			additionalFormats: {jks: key: "bundle.jks"} @exact()
		}
	}
}

"the page's storefront trusts org-roots through SSL_CERT_FILE, and curl through CURL_CA_BUNDLE": test.#TraitRender & _trait & {
	_page: _trustShop
	expect: output: spec: template: spec: {
		volumes: [{name: "trust-bundle", configMap: name: "org-roots"}] @contains()
		containers: [{name: "storefront", env: [{name: "SSL_CERT_FILE", value: "/etc/trust-bundle/trust-bundle.pem"}, {name: "CURL_CA_BUNDLE", value: "/etc/trust-bundle/trust-bundle.pem"}] @exact()}]
	}
}

"the page's Node app adds org-roots through NODE_EXTRA_CA_CERTS": test.#TraitRender & _trait & {
	_page: _trustNode
	expect: output: spec: template: spec: containers: [{name: "checkout", env: [{name: "NODE_EXTRA_CA_CERTS", value: "/etc/trust-bundle/trust-bundle.pem"}] @exact()}]
}
