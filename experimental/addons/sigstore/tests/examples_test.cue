// Each case renders the YAML its docs page shows, character for character: change the two together. The image
// policy, signed-images and verify examples are the same on the guide and their reference pages, as are the mirror's.

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/yaml"
	"strings"
	"vela/test"
)

_comp: {
	_page:      _
	_c:         _page.spec.components[0]
	definition: "sigstore/v1alpha1/" + strings.TrimPrefix(_c.type, "sigstore/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name, appNamespace: _page.metadata.namespace}
	parameter: _c.properties
}

_kubevelaImagesPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: image-policies
	  namespace: vela-system
	spec:
	  components:
	    - name: kubevela-images
	      type: sigstore/v1alpha1/image-policy
	      properties:
	        images:
	          - docker.io/oamdev/vela-core**
	        verify:
	          keyless:
	            issuer: https://token.actions.githubusercontent.com
	            subjectRegExp: ^https://github.com/kubevela/kubevela/\.github/workflows/registry\.yml@refs/tags/v.*$
	"""#)

_signedImagesPage: yaml.Unmarshal(#"""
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
	        - type: sigstore/v1alpha1/signed-images
	          properties:
	            policy: platform-signed
	"""#)

_verifyPage: yaml.Unmarshal(#"""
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
	  workflow:
	    steps:
	      - name: signed
	        type: sigstore/v1alpha1/verify
	        properties:
	          images:
	            - ghcr.io/acme/payments-api:1.4.0
	          policy: platform-signed
	      - name: deploy
	        type: deploy
	"""#)

_warnPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: image-policies
	  namespace: vela-system
	spec:
	  components:
	    - name: platform-signed
	      type: sigstore/v1alpha1/image-policy
	      properties:
	        images:
	          - ghcr.io/acme/**
	        verify:
	          key:
	            secretRef: acme-cosign-pub
	        mode: warn
	"""#)

_mirrorPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: trust-roots
	  namespace: vela-system
	spec:
	  components:
	    - name: sigstore-mirror
	      type: sigstore/v1alpha1/trust-root
	      properties:
	        source:
	          mirror:
	            url: https://tuf.internal.example.com
	            root: '{"signed": {"_type": "root"}}'
	"""#)

_requirePage: yaml.Unmarshal(#"""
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
	  policies:
	    - name: signed
	      type: sigstore-require-signed-images
	      properties:
	        policy: platform-signed
	"""#)

// The air-gapped page shows the policy alone, as a component to add to the mirror's Application.
_internalPolicy: yaml.Unmarshal(#"""
	- name: internal-images
	  type: sigstore/v1alpha1/image-policy
	  properties:
	    images:
	      - registry.internal.example.com/**
	    verify:
	      keyless:
	        issuer: https://dex.internal.example.com
	        subject: ci@internal.example.com
	        fulcioURL: https://fulcio.internal.example.com
	        trustRoot: sigstore-mirror
	"""#)[0]

"image-policy page: vela-core only when KubeVela's release workflow signed it": test.#ComponentRender & _comp & {
	_page: _kubevelaImagesPage
	expect: output: spec: {
		images: [{glob: "index.docker.io/oamdev/vela-core**"}]
		authorities: [{keyless: identities: [{
			issuer:        "https://token.actions.githubusercontent.com"
			subjectRegExp: "^https://github.com/kubevela/kubevela/\\.github/workflows/registry\\.yml@refs/tags/v.*$"
		}]}]
	}
}

"signed-images page: the API opted into platform-signed": test.#TraitRender & {
	_c:         _signedImagesPage.spec.components[0]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: _signedImagesPage.metadata.namespace}
	parameter: _c.traits[0].properties
	// webservice is not in this repo, so the Deployment it renders stands in for it.
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name, spec: template: spec: containers: [{name: _c.name, image: _c.properties.image}]}
	expect: output: spec: template: metadata: labels: "sigstore.oam.dev/policy": "platform-signed"
}

"verify page: the API's image checked against platform-signed before the deploy": test.#WorkflowStepExec & {
	_s:         _verifyPage.spec.workflow.steps[0]
	definition: _s.type
	context: namespace: _verifyPage.metadata.namespace
	parameter: _s.properties
	expect: resources: [{
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: {name: "sigstore-verify-\(strings.SliceRunes(hex.Encode(sha256.Sum256("payments/platform-signed/test-step-id")), 0, 10))", namespace: "payments"}
		spec: template: spec: containers: [{env: [_, {name: "POLICY", value: "platform-signed"}, {name: "IMAGES", value: "ghcr.io/acme/payments-api:1.4.0"}, _]}]
	}]
}

"scope page: a key-signed policy rolled out in warn mode": test.#ComponentRender & _comp & {
	_page: _warnPage
	expect: output: spec: {
		mode: "warn"
		authorities: [{key: secretRef: name: "acme-cosign-pub"}]
	}
}

"air-gapped page: a TUF mirror, its root stored as base64": test.#ComponentRender & _comp & {
	_page: _mirrorPage
	expect: output: spec: remote: {mirror: "https://tuf.internal.example.com", root: base64.Encode(null, "{\"signed\": {\"_type\": \"root\"}}")}
}

"air-gapped page: keyless against a private Fulcio through the mirror": test.#ComponentRender & _comp & {
	_page: {metadata: _mirrorPage.metadata, spec: components: [_internalPolicy]}
	expect: output: spec: authorities: [{
		keyless: {url: "https://fulcio.internal.example.com", trustRootRef: "sigstore-mirror"}
		ctlog: trustRootRef: "sigstore-mirror"
	}]
}

"require-signed-images page: the API given the trait for platform-signed": test.#ApplicationPolicyRender & {
	definition: "../definitions/sigstore-require-signed-images"
	context: namespace: _requirePage.metadata.namespace
	parameter: _requirePage.spec.policies[0].properties
	spec: components: _requirePage.spec.components
	expect: output: components: [{name: "api", traits: [{type: "sigstore/v1alpha1/signed-images", properties: policy: "platform-signed"}]}]
}
