import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

wait: {
	type:        "workflow-step"
	alias:       "Wait for a RayJob"
	description: "Waits until a KubeRay RayJob finishes, and fails the step if the job fails, so later steps run on its results."
}

template: {
	_ns: *parameter.namespace | context.namespace

	job: kube.#Read & {
		$params: {
			if parameter.cluster != _|_ {cluster: parameter.cluster}
			value: {
				apiVersion: "ray.io/v1"
				kind:       "RayJob"
				metadata: {name: parameter.name, namespace: _ns}
			}
		}
	}

	_found: job.$returns.err == _|_
	_s: *job.$returns.value.status | {}
	_d:  *_s.jobDeploymentStatus | ""
	_js: *_s.jobStatus | ""
	// KubeRay appends the job's logs to a failed job's message, and Ray writes some over many lines: the first line
	// says what went wrong, and the rest belongs in the dashboard.
	_logs:  ", last available logs"
	_lines: strings.Split(*_s.message | "", "\n")
	_msg: [
		if strings.Contains(_lines[0], _logs) {"\(strings.Split(_lines[0], _logs)[0]); its logs are in the dashboard or the submitter Job's pod"},
		if len(_lines) > 1 {"\(_lines[0]); more in the dashboard"},
		_lines[0],
	][0]
	_why: [
		if _s.reason != _|_ if _s.message != _|_ {"\(_s.reason): \(_msg)"},
		if _s.message != _|_ {_msg},
		if _s.reason != _|_ {_s.reason},
		"KubeRay gave no reason",
	][0]
	_failed:  _found && (_d == "Failed" || _d == "ValidationFailed")
	_stopped: _found && _d == "Complete" && _js != "SUCCEEDED"
	_done:    _found && _d == "Complete" && _js == "SUCCEEDED"

	if _failed {
		failed: builtin.#Fail & {$params: message: "RayJob \(parameter.name) failed: \(_why)"}
	}
	if _stopped {
		stopped: builtin.#Fail & {$params: message: "RayJob \(parameter.name) ended \(_js)"}
	}

	// What a later step reads through the step's outputs, such as valueFrom: result.jobId. Outputs resolve on every
	// run of the step, waiting included, so result is there from the first, empty until the job succeeds.
	result: {
		jobId:        *_s.jobId | ""
		message:      *_s.message | ""
		dashboardURL: *_s.dashboardURL | ""
	}
	if _done {
		succeeded: builtin.#Message & {$params: message: "RayJob \(parameter.name) succeeded: job \(result.jobId)"}
	}

	_waiting: [
		if !_found {"Waiting for RayJob \(parameter.name) in \(_ns)"},
		if _done || _failed || _stopped {""},
		if _d == "Suspended" || _d == "Suspending" {"Waiting for RayJob \(parameter.name) to finish: suspended, waiting in a queue?"},
		if _d == "" || _d == "Initializing" || _d == "Waiting" {"Waiting for RayJob \(parameter.name) to finish: starting its cluster"},
		"Waiting for RayJob \(parameter.name) to finish: job \([if _js != "" {_js}, "PENDING"][0])",
	][0]

	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}

	parameter: {
		// +usage=The RayJob to wait for: the name of the kuberay/v1alpha1/ray-job component that makes it
		// +ui:label=Job
		// +ui:placeholder=pi
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The RayJob's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The cluster the RayJob runs on, for an Application that deploys it to another. Default: the hub
		// +ui:advanced
		// +ui:label=Cluster
		// +ui:optionsFrom=clusters
		cluster?: string
	}
}
