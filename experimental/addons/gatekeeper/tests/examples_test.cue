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
	  name: platform-policies
	  namespace: platform
	spec:
	  components:
	    - name: platform-require-team
	      type: gatekeeper/v1alpha1/labels
	      properties:
	        match:
	          kinds:
	            - apiGroups:
	                - apps
	              kinds:
	                - Deployment
	          namespaces:
	            - shop
	        labels:
	          - key: team
	        message: every Deployment in shop needs a team label
	"""#)

_policyPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: no-latest
	  namespace: platform
	spec:
	  components:
	    - name: no-latest-template
	      type: gatekeeper/v1alpha1/policy
	      properties:
	        kind: K8sNoLatest
	        engine:
	          cel:
	            variables:
	              - name: containers
	                expression: "has(object.spec.containers) ? object.spec.containers : []"
	            validations:
	              - expression: "variables.containers.all(c, !c.image.endsWith(':latest'))"
	                message: images must not use the latest tag
	    - name: no-latest
	      type: gatekeeper/v1alpha1/constraint
	      dependsOn:
	        - no-latest-template
	      properties:
	        kind: K8sNoLatest
	        match:
	          kinds:
	            - kinds:
	                - Pod
	"""#)

_constraintPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: namespace-owners
	  namespace: platform
	spec:
	  components:
	    - name: platform-namespace-owner
	      type: gatekeeper/v1alpha1/constraint
	      properties:
	        kind: K8sRequiredLabels
	        enforcementAction: dryrun
	        match:
	          kinds:
	            - kinds:
	                - Namespace
	        parameters:
	          labels:
	            - key: owner
	"""#)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "../crates/gatekeeper/v1alpha1/definitions/" + strings.TrimPrefix(_c.type, "gatekeeper/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: _c.properties
}

"the guide's constraint refuses Deployments in shop without a team label": test.#ComponentRender & _comp & {
	_page: _guidePage
	expect: output: {
		apiVersion: "constraints.gatekeeper.sh/v1beta1"
		kind:       "K8sRequiredLabels"
		metadata: name: "platform-require-team"
		spec: {
			enforcementAction: "deny"
			match: {kinds: [{apiGroups: ["apps"], kinds: ["Deployment"]}], namespaces: ["shop"]}
			parameters: {labels: [{key: "team"}], message: "every Deployment in shop needs a team label"}
		}
	}
}

"the policy page's template refuses images on the latest tag, in CEL": test.#ComponentRender & _comp & {
	_page: _policyPage
	expect: output: {
		kind: "ConstraintTemplate"
		metadata: name: "k8snolatest"
		spec: {
			crd: spec: names: kind: "K8sNoLatest"
			targets: [{code: [{engine: "K8sNativeValidation", source: validations: [{message: "images must not use the latest tag"}]}]}]
		}
	}
}

"the policy page's constraint waits for its template and covers Pods": test.#ComponentRender & _comp & {
	_page: _policyPage
	_i:    1
	_c: dependsOn: ["no-latest-template"]
	expect: output: {
		kind: "K8sNoLatest"
		metadata: name: "no-latest"
		spec: {enforcementAction: "deny", match: kinds: [{kinds: ["Pod"]}]}
	}
}

"the constraint page's constraint reports namespaces without an owner, refusing nothing": test.#ComponentRender & _comp & {
	_page: _constraintPage
	expect: output: {
		kind: "K8sRequiredLabels"
		metadata: name: "platform-namespace-owner"
		spec: {
			enforcementAction: "dryrun"
			match: kinds: [{kinds: ["Namespace"]}]
			parameters: labels: [{key: "owner"}]
		}
	}
}
