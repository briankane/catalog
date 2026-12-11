import (
	"vela/builtin"
	"vela/kube"
)

wait: {
	type:        "workflow-step"
	alias:       "Wait for a Rollout"
	description: "Waits until an Argo Rollouts Rollout is healthy, or paused for a promote, and fails the step if it degrades, so the next step runs on a finished rollout."
}

template: {
	_ns: *parameter.namespace | context.namespace

	rollout: kube.#Read & {
		$params: {
			if parameter.cluster != _|_ {cluster: parameter.cluster}
			value: {
				apiVersion: "argoproj.io/v1alpha1"
				kind:       "Rollout"
				metadata: {name: parameter.component, namespace: _ns}
			}
		}
	}

	_found: rollout.$returns.err == _|_
	_r: *rollout.$returns.value | {}
	_s: *_r.status | {}
	_phase: *_s.phase | ""
	// A phase from before the latest change to the Rollout or its Deployment is stale.
	_caughtUp: (*_s.observedGeneration | "") == "\(*_r.metadata.generation | 0)" && (*_r.metadata.annotations["rollout.argoproj.io/workload-generation"] | "") == (*_s.workloadObservedGeneration | "")
	_steps: *_r.spec.strategy.canary.steps | []
	_at: [if len(_steps) > 0 {" at step \((*_s.currentStepIndex | 0)+1) of \(len(_steps))"}, ""][0]
	_why: *_s.pauseConditions[0].reason | *_s.message | "paused"
	_msg: [if _s.message != _|_ if _s.message != "" {": \(_s.message)"}, ""][0]
	_state: [
		if _phase == "Paused" {"paused\(_at) (\(_why))"},
		if _phase == "Progressing" {"progressing\(_at)\(_msg)"},
		"\(_phase)\(_msg)",
	][0]
	_name:  "Rollout \(parameter.component)"
	_ready: _found && _caughtUp && (_phase == "Healthy" || (parameter.until == "Paused" && _phase == "Paused"))

	if _found if _caughtUp if _phase == "Degraded" {
		failed: builtin.#Fail & {$params: message: "\(_name) is degraded\(_msg)"}
	}

	_waiting: [
		if !_found {"Waiting for \(_name) in \(_ns)"},
		if !_caughtUp {"Waiting for Argo Rollouts to take up \(_name)'s latest change"},
		if _ready {""},
		if parameter.until == "Paused" {"Waiting for \(_name) to pause: \(_state)"},
		"Waiting for \(_name) to be healthy: \(_state)",
	][0]

	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}

	if _ready {
		done: builtin.#Message & {$params: message: [if _phase == "Healthy" {"\(_name) is healthy"}, "\(_name) is \(_state)"][0]}
	}

	parameter: {
		// +usage=The Rollout to wait for: the name of the component carrying the argo-rollouts/v1alpha1/rollout trait
		// +ui:label=Component
		// +ui:placeholder=shop
		component: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=Healthy waits for the rollout to finish; Paused also stops at a pause waiting for a promote
		// +ui:label=Until
		// +ui:optionLabel=Healthy:Healthy
		// +ui:optionLabel=Paused:Paused, or healthy
		until: *"Healthy" | "Paused"
		// +usage=The Rollout's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The cluster the Rollout runs on, for an Application that deploys it to another. Default: the hub
		// +ui:advanced
		// +ui:label=Cluster
		// +ui:optionsFrom=clusters
		cluster?: string
	}
}
