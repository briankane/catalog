// Each case runs the YAML its docs page shows, character for character: change the two together.
import (
	"encoding/yaml"
	"vela/test"
)

_guideRun: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1alpha1
	kind: WorkflowRun
	metadata:
	  name: release-shop
	  namespace: shop
	spec:
	  workflowSpec:
	    steps:
	      - name: deploy
	        type: apply-app
	        properties:
	          data:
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
	                    image: nginx:1.29
	                    ports:
	                      - port: 80
	                        expose: true
	      - name: smoke-test
	        type: request
	        properties:
	          url: http://web.shop
	      - name: approve
	        type: suspend
	      - name: announce
	        type: print-message-in-status
	        forEach:
	          items: [payments, storefront]
	        inputs:
	          - from: each.item
	            parameterKey: message
	"""#)

_applyAppPage: [for d in yaml.UnmarshalStream(#"""
	apiVersion: v1
	kind: ConfigMap
	metadata:
	  name: shop-release
	  namespace: releases
	data:
	  application: |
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
	            image: nginx:1.29
	---
	apiVersion: core.oam.dev/v1alpha1
	kind: WorkflowRun
	metadata:
	  name: release-shop
	  namespace: releases
	spec:
	  workflowSpec:
	    steps:
	      - name: deploy
	        type: apply-app
	        properties:
	          ref:
	            name: shop-release
	"""#) {d}]

_readAppPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1alpha1
	kind: WorkflowRun
	metadata:
	  name: shop-once
	  namespace: shop
	spec:
	  workflowSpec:
	    steps:
	      - name: check
	        type: read-app
	        properties:
	          name: shop
	      - name: create
	        type: apply-app
	        if: status.check.message == "Application not found"
	        properties:
	          data:
	            apiVersion: core.oam.dev/v1beta1
	            kind: Application
	            metadata:
	              name: shop
	            spec:
	              components:
	                - name: web
	                  type: webservice
	                  properties:
	                    image: nginx:1.29
	"""#)

_addonOperationPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1alpha1
	kind: WorkflowRun
	metadata:
	  name: enable-fluxcd
	  namespace: vela-system
	spec:
	  workflowSpec:
	    steps:
	      - name: enable
	        type: addon-operation
	        properties:
	          addonName: fluxcd
	          operation: enable
	          args:
	            - --version=4.0.0
	            - onlyHelmComponents=true
	"""#)

_chatGPTPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1alpha1
	kind: WorkflowRun
	metadata:
	  name: ask
	  namespace: default
	spec:
	  workflowSpec:
	    steps:
	      - name: ask
	        type: request
	        properties:
	          url: https://api.openai.com/v1/chat/completions
	          method: POST
	          timeout: 60s
	          headersFromSecret:
	            - header: Authorization
	              secret: openai
	              key: authorization
	          body:
	            model: gpt-4o-mini
	            messages:
	              - role: user
	                content: Summarise this release's changes
	"""#)

_running: {metadata: generation: 1, status: {status: "running", observedGeneration: 1}}

"the guide's deploy step applies the shop and passes once it runs": test.#WorkflowStepExec & {
	definition: "../definitions/apply-app"
	context: namespace: _guideRun.metadata.namespace
	parameter: _guideRun.spec.workflowSpec.steps[0].properties
	mocks: "vela/op": "#Apply": [{$returns: value: _running}]
	expect: {
		phase: "succeeded"
		calls: "vela/op": "#Apply": [{$params: value: {kind: "Application", metadata: {name: "shop", namespace: "shop"}}}]
	}
}

"the apply-app page's run reads the shop from its ConfigMap in the run's namespace": test.#WorkflowStepExec & {
	definition: "../definitions/apply-app"
	context: namespace: _applyAppPage[1].metadata.namespace
	parameter: _applyAppPage[1].spec.workflowSpec.steps[0].properties
	resources: [_applyAppPage[0]]
	mocks: "vela/op": "#Apply": [{$returns: value: _running}]
	expect: {
		phase: "succeeded"
		calls: "vela/op": "#Apply": [{$params: value: {kind: "Application", metadata: {name: "shop", namespace: "shop"}}}]
	}
}

"the read-app page's check says the shop isn't there, which the create step's if reads": test.#WorkflowStepExec & {
	definition: "../definitions/read-app"
	context: namespace: _readAppPage.metadata.namespace
	parameter: _readAppPage.spec.workflowSpec.steps[0].properties
	mocks: "vela/op": "#Read": [{$returns: err: "applications.core.oam.dev \"shop\" not found"}]
	expect: {phase: "succeeded", message: "Application not found"}
}

"the read-app page's create step applies the shop": test.#WorkflowStepExec & {
	definition: "../definitions/apply-app"
	context: namespace: _readAppPage.metadata.namespace
	parameter: _readAppPage.spec.workflowSpec.steps[1].properties
	mocks: "vela/op": "#Apply": [{$returns: value: _running}]
	expect: phase: "succeeded"
}

"the addon-operation page's step runs vela addon enable fluxcd with its version and parameter": test.#WorkflowStepExec & {
	definition: "../definitions/addon-operation"
	context: {appName: _addonOperationPage.metadata.name, stepName: "enable"}
	parameter: _addonOperationPage.spec.workflowSpec.steps[0].properties
	expect: calls: "vela/op": "#Apply": [{$params: value: spec: template: spec: containers: [{
		command: ["vela", "addon", "enable", "fluxcd", "--version=4.0.0", "onlyHelmComponents=true"] @exact()
	}]}]
}

// request is KubeVela's own step, not the addon's, so the page's run is held to the shape chat-gpt's replacement relies
// on: the key read from a Secret, never written into the run. The addon render carries the check.
"the chat-gpt page's request reads the key from a Secret, and chat-gpt says to use it": test.#AddonRender & {
	addon: ".."
	_step: _chatGPTPage.spec.workflowSpec.steps[0] & {
		type: "request"
		properties: {
			headersFromSecret: [{header: "Authorization", secret: "openai", key: "authorization"}]
			header?: Authorization?: _|_
		}
	}
	expect: definitions: WorkflowStepDefinition: "chat-gpt": metadata: annotations: "definition.oam.dev/description": =~"use the request step with a header from a Secret"
}
