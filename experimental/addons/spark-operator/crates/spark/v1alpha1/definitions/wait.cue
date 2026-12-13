import (
	"vela/builtin"
	"vela/kube"
)

wait: {
	type:        "workflow-step"
	alias:       "Wait for a Spark Application"
	description: "Waits until a SparkApplication completes, and fails the step if it fails, so later steps run on its output."
}

template: {
	_ns: *parameter.namespace | context.namespace

	run: kube.#Read & {
		$params: {
			if parameter.cluster != _|_ {cluster: parameter.cluster}
			value: {
				apiVersion: "sparkoperator.k8s.io/v1beta2"
				kind:       "SparkApplication"
				metadata: {name: parameter.application, namespace: _ns}
			}
		}
	}

	_found: run.$returns.err == _|_
	_s: *run.$returns.value.status | {}
	_state: *_s.applicationState.state | ""
	_err:   *_s.applicationState.errorMessage | ""
	_running: len([for _, v in *_s.executorState | {} if v == "RUNNING" {v}])
	_why: [if _err != "" {": \(_err)"}, ""][0]

	if _found if _state == "FAILED" {
		failed: builtin.#Fail & {$params: message: "SparkApplication \(parameter.application) failed\(_why)"}
	}
	if _found if _state == "SUBMISSION_FAILED" {
		failed: builtin.#Fail & {$params: message: "SparkApplication \(parameter.application) couldn't be submitted\(_why)"}
	}

	_progress: [
		if _state == "" {"not submitted yet"},
		if _state == "SUBMITTED" {"submitted"},
		if _state == "RUNNING" if _running == 0 {"running, starting executors"},
		if _state == "RUNNING" if _running == 1 {"running, 1 executor"},
		if _state == "RUNNING" {"running, \(_running) executors"},
		if _state == "SUSPENDING" || _state == "SUSPENDED" {"suspended, waiting in a queue"},
		if _state == "FAILING" {"failing, a retry may follow"},
		if _state == "INVALIDATING" || _state == "PENDING_RERUN" {"running again"},
		"\(_state)",
	][0]
	_waiting: [
		if !_found {"Waiting for SparkApplication \(parameter.application) in \(_ns)"},
		if _state == "COMPLETED" {""},
		"Waiting for SparkApplication \(parameter.application) to complete: \(_progress)",
	][0]

	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}

	// What later steps can read, through outputs with valueFrom: state, sparkApplicationId and terminationTime.
	state: _state
	if _s.sparkApplicationId != _|_ {sparkApplicationId: _s.sparkApplicationId}
	if _s.terminationTime != _|_ {terminationTime: _s.terminationTime}

	parameter: {
		// +usage=The SparkApplication to wait for: the name of the spark/v1alpha1/application component that makes it
		// +ui:label=Application
		// +ui:placeholder=etl
		application: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The SparkApplication's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The cluster the SparkApplication runs on, for an Application that deploys it to another. Default: the hub
		// +ui:advanced
		// +ui:label=Cluster
		// +ui:optionsFrom=clusters
		cluster?: string
	}
}
