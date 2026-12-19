// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_comp: {
	_page:      _
	_c:         _page.spec.components[0]
	definition: "spire/v1alpha1/" + strings.TrimPrefix(_c.type, "spire/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name, appNamespace: _page.metadata.namespace}
	parameter: _c.properties
}

_workloadAPIPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: payments
	  namespace: payments
	spec:
	  components:
	    - name: api
	      type: webservice
	      properties:
	        image: ghcr.io/acme/payments-api:1.4.0
	      traits:
	        - type: spire/v1alpha1/workload-api
	          properties:
	            identity: payments-api
	"""#)

_spiffeIDPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: identities
	  namespace: vela-system
	spec:
	  components:
	    - name: payments-api
	      type: spire/v1alpha1/spiffe-id
	      properties:
	        path: /payments/api
	        namespaces: [payments]
	        identity: payments-api
	        dnsNames: [api.payments.svc]
	"""#)

_federationPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: federation
	  namespace: vela-system
	spec:
	  components:
	    - name: us
	      type: spire/v1alpha1/federation
	      properties:
	        trustDomain: us.example.com
	        bundleEndpointURL: https://spire-bundle.us.example.com:8443
	        profile:
	          httpsSpiffe:
	            endpointSPIFFEID: spiffe://us.example.com/spire/server
	"""#)

"workload-api page: the Workload API in a webservice, for the identity payments-api": test.#TraitRender & {
	_c:         _workloadAPIPage.spec.components[0]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: _workloadAPIPage.metadata.namespace}
	parameter: _c.traits[0].properties
	// webservice is not in this repo, so the Deployment it renders stands in for it.
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name, spec: template: spec: containers: [{name: _c.name, image: _c.properties.image}]}
	expect: output: spec: template: {
		metadata: labels: {"spire.oam.dev/workload-api": "true", "spire.oam.dev/identity": "payments-api"}
		spec: containers: [{name: "api", env: [{name: "SPIFFE_ENDPOINT_SOCKET"}]}]
	}
}

"spiffe-id page: /payments/api for the pods in payments marked payments-api, with a DNS name": test.#ComponentRender & _comp & {
	_page: _spiffeIDPage
	expect: output: spec: {
		spiffeIDTemplate: "spiffe://{{ .TrustDomain }}/payments/api"
		podSelector: matchLabels: "spire.oam.dev/identity": "payments-api"
		dnsNameTemplates: ["api.payments.svc"]
	}
}

"federation page: us.example.com by SPIRE's own bundle endpoint": test.#ComponentRender & _comp & {
	_page: _federationPage
	expect: output: spec: {
		trustDomain: "us.example.com"
		bundleEndpointProfile: {type: "https_spiffe", endpointSPIFFEID: "spiffe://us.example.com/spire/server"}
	}
}
