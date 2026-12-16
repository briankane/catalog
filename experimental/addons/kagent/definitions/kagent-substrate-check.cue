import (
	"vela/builtin"
	"vela/kube"
)

"kagent-substrate-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Checks that Agent Substrate is up before kagent 1.x installs: the agent-substrate addon running, and its API server ready."
}
template: {
	// The agent-substrate addon's Application, and Substrate's API server, which kagent's controller calls as it starts.
	addon: kube.#Read & {$params: value: {
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: {name: "addon-agent-substrate", namespace: "vela-system"}
	}}
	api: kube.#Read & {$params: value: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: "ate-api-server", namespace: "ate-system"}
	}}

	_addonFound: addon.$returns.err == _|_
	_status: *addon.$returns.value.status | {}
	_phase: *_status.status | "starting"
	// The first step that has not succeeded, whose message says why: the preflight's names what the cluster lacks.
	_stuck: [for s in *_status.workflow.steps | [] if s.phase != "succeeded" && s.phase != "skipped" {s}]
	_why: [for s in _stuck if s.message != _|_ if s.message != "" {": step \(s.name) says \(s.message)"}, ""][0]

	_api: *api.$returns.value.status | {}
	_apiReady: api.$returns.err == _|_ && (*_api.readyReplicas | 0) > 0

	let Status = "see vela status addon-agent-substrate -n vela-system"
	if !_addonFound {
		missing: builtin.#Fail & {$params: message: "kagent 1.x runs on Agent Substrate, and the agent-substrate addon is not enabled: vela addon enable agent-substrate, then upgrade kagent again"}
	}
	if _addonFound if _phase == "workflowFailed" || _phase == "workflowTerminated" {
		failed: builtin.#Fail & {$params: message: "kagent 1.x runs on Agent Substrate, and the agent-substrate addon failed to install\(_why): \(Status)"}
	}

	_waiting: [
		if _addonFound if _phase != "running" {"Waiting for the agent-substrate addon, which is \(_phase)\(_why): \(Status)"},
		if !_apiReady {"Waiting for Agent Substrate's API server, ate-api-server in ate-system, to be ready"},
		"",
	][0]
	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}
}
