import "vela/test"

_check: {
	definition: "../definitions/kagent-substrate-check"
	crds: ["crds/applications.yaml"]
	context: namespace: "vela-system"
}

// _addon is the agent-substrate addon's Application in the phase given, its workflow's steps as given.
_addon: {
	_phase: string
	_steps: [...{...}]
	out: {
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: {name: "addon-agent-substrate", namespace: "vela-system"}
		spec: components: []
		status: {status: _phase, workflow: steps: _steps}
	}
}

// _api is Substrate's API server with the ready replicas given.
_api: {
	_ready: int
	out: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: "ate-api-server", namespace: "ate-system"}
		spec: {
			selector: matchLabels: app: "ate-api-server"
			template: {
				metadata: labels: app: "ate-api-server"
				spec: containers: [{name: "api", image: "ghcr.io/kagent-dev/substrate/ate-api-server:v1.0.1"}]
			}
		}
		status: {replicas: 1, readyReplicas: _ready}
	}
}

"passes once the agent-substrate addon is running and its API server ready": test.#WorkflowStepExec & _check & {
	resources: [(_addon & {_phase: "running"}).out, (_api & {_ready: 1}).out]
	expect: phase: "succeeded"
}

"refuses when the agent-substrate addon is not enabled, naming the command": test.#WorkflowStepExec & _check & {
	resources: [(_api & {_ready: 1}).out]
	expect: {phase: "failed", message: =~"kagent 1.x runs on Agent Substrate, and the agent-substrate addon is not enabled: vela addon enable agent-substrate"}
}

"refuses when the agent-substrate addon failed, passing on what its preflight said": test.#WorkflowStepExec & _check & {
	resources: [(_addon & {
		_phase: "workflowFailed"
		_steps: [{name: "install-owners", phase: "succeeded"}, {name: "preflight", phase: "failed", message: "the API server does not serve certificates.k8s.io PodCertificateRequest"}]
	}).out]
	expect: {
		phase:   "failed"
		message: =~"the agent-substrate addon failed to install: step preflight says the API server does not serve certificates.k8s.io PodCertificateRequest: see vela status addon-agent-substrate -n vela-system"
	}
}

"waits while the agent-substrate addon is still installing": test.#WorkflowStepExec & _check & {
	resources: [(_addon & {_phase: "runningWorkflow", _steps: [{name: "deploy", phase: "running", message: "waiting for substrate"}]}).out]
	expect: {phase: "running", message: =~"Waiting for the agent-substrate addon, which is runningWorkflow: step deploy says waiting for substrate"}
}

"waits for Substrate's API server once the addon runs": test.#WorkflowStepExec & _check & {
	resources: [(_addon & {_phase: "running"}).out, (_api & {_ready: 0}).out]
	expect: {phase: "running", message: =~"Waiting for Agent Substrate's API server, ate-api-server in ate-system, to be ready"}
}
