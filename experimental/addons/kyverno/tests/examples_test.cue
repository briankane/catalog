// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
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
	    - name: require-team
	      type: kyverno/v1alpha1/validating-policy
	      properties:
	        resources:
	          - group: apps
	            resource: deployments
	        rules:
	          - expression: "has(object.metadata.labels) && 'team' in object.metadata.labels"
	            message: every Deployment needs a team label
	        action: Deny
	    - name: orders
	      type: webservice
	      properties:
	        image: nginx:1.27
	      traits:
	        - type: kyverno/v1alpha1/policy-exception
	          properties:
	            policies:
	              - name: require-team
	            reason: orders predates the team label; tracked in SHOP-142
	            expiresAt: "2027-01-31T00:00:00Z"
	"""#)

_validating_policyPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: platform-policies
	  namespace: default
	spec:
	  components:
	    - name: disallow-host-path
	      type: kyverno/v1alpha1/validating-policy
	      properties:
	        scope: cluster
	        resources:
	          - resource: pods
	        rules:
	          - expression: "!has(object.spec.volumes) || object.spec.volumes.all(v, !has(v.hostPath))"
	            message: hostPath volumes are not allowed
	        namespaceSelector:
	          matchLabels:
	            tier: apps
	"""#)

_image_policyPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-images
	  namespace: shop
	spec:
	  components:
	    - name: signed-images
	      type: kyverno/v1alpha1/image-policy
	      properties:
	        images:
	          - ghcr.io/acme/*
	        verify:
	          keyless:
	            issuer: https://token.actions.githubusercontent.com
	            subject: https://github.com/acme/shop/.github/workflows/release.yaml@refs/heads/main
	        action: Deny
	"""#)

_policy_exceptionPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: logging
	  namespace: logging
	spec:
	  components:
	    - name: log-shipper
	      type: daemon
	      properties:
	        image: timberio/vector:0.43.0-debian
	      traits:
	        - type: kyverno/v1alpha1/policy-exception
	          properties:
	            policies:
	              - kind: ValidatingPolicy
	                name: disallow-host-path
	            reason: the log shipper reads /var/log from the node
	"""#)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "../crates/kyverno/v1alpha1/definitions/" + strings.TrimPrefix(_c.type, "kyverno/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: _c.properties
}
_trait: {
	_page:      _
	_ci:        *0 | int
	_i:         *0 | int
	_c:         _page.spec.components[_ci]
	_t:         _c.traits[_i]
	definition: "../crates/kyverno/v1alpha1/definitions/" + strings.TrimPrefix(_t.type, "kyverno/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name}
	parameter: _t.properties
}

"the guide's policy denies Deployments in shop without a team label": test.#ComponentRender & _comp & {
	_page: _guidePage
	expect: output: {
		kind: "NamespacedValidatingPolicy"
		metadata: namespace: "shop"
		spec: {
			validationActions: ["Deny"]
			matchConstraints: resourceRules: [{apiGroups: ["apps"], resources: ["deployments"]}]
		}
	}
}

"the guide's exception lets orders through require-team until the end of January": test.#TraitRender & _trait & {
	_page: _guidePage
	_ci:   1
	expect: outputs: exception: spec: {
		policyRefs: [{kind: "NamespacedValidatingPolicy", name: "require-team"}]
		expiresAt: "2027-01-31T00:00:00Z"
	}
}

"the validating-policy page's policy covers pods in namespaces labelled tier=apps": test.#ComponentRender & _comp & {
	_page: _validating_policyPage
	expect: output: {
		kind: "ValidatingPolicy"
		spec: {
			validationActions: ["Audit"]
			matchConstraints: namespaceSelector: matchLabels: tier: "apps"
		}
	}
}

"the image-policy page's policy wants ghcr.io/acme images signed by the release workflow": test.#ComponentRender & _comp & {
	_page: _image_policyPage
	expect: output: spec: {
		validationActions: ["Deny"]
		matchImageReferences: [{glob: "ghcr.io/acme/*"}]
		attestors: [{cosign: keyless: identities: [{subject: "https://github.com/acme/shop/.github/workflows/release.yaml@refs/heads/main"}]}]
	}
}

"the policy-exception page's exception names the cluster policy": test.#TraitRender & _trait & {
	_page: _policy_exceptionPage
	expect: outputs: exception: {
		metadata: namespace: "logging"
		spec: policyRefs: [{kind: "ValidatingPolicy", name: "disallow-host-path"}]
	}
}
