import "vela/test"

_app: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	metadata: {name: "shop", namespace: "shop", generation: 2}
	spec: components: [{name: "web", type: "webservice", properties: image: "nginx:1.29"}]
}

"apply-app applies the Application it is given and finishes once it runs at its latest generation": test.#WorkflowStepExec & {
	definition: "../definitions/apply-app"
	parameter: data: _app
	mocks: "vela/op": "#Apply": [{$returns: value: _app & {status: {status: "running", observedGeneration: 2}}}]
	expect: {
		phase: "succeeded"
		calls: "vela/op": "#Apply": [{$params: value: metadata: name: "shop"}]
	}
}

"apply-app waits while the Application hasn't caught up with its spec": test.#WorkflowStepExec & {
	definition: "../definitions/apply-app"
	parameter: data: _app
	mocks: "vela/op": "#Apply": [{$returns: value: _app & {status: {status: "running", observedGeneration: 1}}}]
	expect: phase: "running"
}

"apply-app waits on an Application with no status yet, as one just created has": test.#WorkflowStepExec & {
	definition: "../definitions/apply-app"
	parameter: data: _app
	mocks: "vela/op": "#Apply": [{$returns: value: _app}]
	expect: phase: "running"
}

"apply-app reads the Application from a ConfigMap's key": test.#WorkflowStepExec & {
	definition: "../definitions/apply-app"
	context: namespace: "releases"
	parameter: ref: name: "shop-release"
	resources: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: "shop-release", namespace: "releases"}
		data: application: """
			apiVersion: core.oam.dev/v1beta1
			kind: Application
			metadata:
			  name: shop
			  namespace: shop
			spec:
			  components: []
			"""
	}]
	mocks: "vela/op": "#Apply": [{$returns: value: {metadata: generation: 1, status: {status: "running", observedGeneration: 1}}}]
	expect: {
		phase: "succeeded"
		calls: "vela/op": "#Apply": [{$params: value: {kind: "Application", metadata: name: "shop"}}]
	}
}

"read-app reads the Application and says so": test.#WorkflowStepExec & {
	definition: "../definitions/read-app"
	parameter: {name: "shop", namespace: "shop"}
	mocks: "vela/op": "#Read": [{$returns: value: _app}]
	expect: {phase: "succeeded", message: "Application read successfully"}
}

"read-app reads from the run's namespace when given none": test.#WorkflowStepExec & {
	definition: "../definitions/read-app"
	context: namespace: "releases"
	parameter: name: "shop"
	// What a read returns is unified with what it asked for, so a read elsewhere conflicts with this.
	mocks: "vela/op": "#Read": [{$returns: value: metadata: {name: "shop", namespace: "releases"}}]
	expect: {phase: "succeeded", message: "Application read successfully"}
}

"read-app says when the Application isn't there": test.#WorkflowStepExec & {
	definition: "../definitions/read-app"
	parameter: name: "shop"
	mocks: "vela/op": "#Read": [{$returns: err: "applications.core.oam.dev \"shop\" not found"}]
	expect: message: "Application not found"
}

"addon-operation runs vela addon in a Job in vela-system, as KubeVela's own account, with vela-cli 1.12": test.#WorkflowStepExec & {
	definition: "../definitions/addon-operation"
	context: {appName: "enable-addon", stepName: "enable"}
	parameter: {addonName: "fluxcd", args: ["--version=4.0.0"]}
	expect: {
		phase: "running"
		calls: "vela/op": "#Apply": [{$params: value: {
			kind: "Job"
			metadata: {name: =~"^enable-addon-", namespace: "vela-system"}
			spec: template: spec: {
				serviceAccount: "kubevela-vela-core"
				containers: [{
					image: "oamdev/vela-cli:v1.12.0"
					command: ["vela", "addon", "enable", "fluxcd", "--version=4.0.0"] @exact()
				}]
			}
		}}]
	}
}

"addon-operation without args runs the operation alone": test.#WorkflowStepExec & {
	definition: "../definitions/addon-operation"
	context: {appName: "disable-addon", stepName: "disable"}
	parameter: {addonName: "fluxcd", operation: "disable"}
	expect: calls: "vela/op": "#Apply": [{$params: value: spec: template: spec: containers: [{command: ["vela", "addon", "disable", "fluxcd"] @exact()}]}]
}

"addon-operation fails once the Job has failed three times": test.#WorkflowStepExec & {
	definition: "../definitions/addon-operation"
	context: {appName: "enable-addon", stepName: "enable"}
	parameter: addonName: "fluxcd"
	mocks: "vela/op": {
		"#Apply": [{$returns: value: status: failed: 3}]
		"#Log": [{}]
	}
	expect: {phase: "failed", message: "enable addon failed"}
}

"chat-gpt is deprecated, hidden from VelaUX's step lists, and still installed for the runs that use it": test.#AddonRender & {
	addon: ".."
	expect: definitions: WorkflowStepDefinition: "chat-gpt": metadata: labels: {
		"custom.definition.oam.dev/deprecated": "true"
		"custom.definition.oam.dev/scope":      "WorkflowRun"
	}
}
