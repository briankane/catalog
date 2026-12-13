import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

snapshot: {
	type:        "workflow-step"
	alias:       "Flink Savepoint"
	description: "Takes a savepoint or checkpoint of a Flink job now, through a FlinkStateSnapshot, and waits until it completes: before an upgrade, say, to roll back to. Its path is the step's output, for a later job's initialSavepointPath."
}

template: {
	_ns:   *parameter.namespace | context.namespace
	_name: "\(parameter.deployment)-\(context.stepSessionID)"
	_what: [if parameter.type == "checkpoint" {"Checkpoint"}, "Savepoint"][0]

	// One FlinkStateSnapshot per run of the step: the same name while it waits, a new one each run.
	apply: kube.#Apply & {
		$params: {
			if parameter.cluster != "" {cluster: parameter.cluster}
			value: {
				apiVersion: "flink.apache.org/v1beta1"
				kind:       "FlinkStateSnapshot"
				metadata: {name: _name, namespace: _ns}
				spec: {
					jobReference: {kind: parameter.kind, name: parameter.deployment}
					if parameter.type == "savepoint" {
						savepoint: {
							if parameter.path != _|_ {path: parameter.path}
							if parameter.formatType != _|_ {formatType: parameter.formatType}
							disposeOnDelete: parameter.disposeOnDelete
							alreadyExists:   false
						}
					}
					if parameter.type == "checkpoint" {checkpoint: {}}
					backoffLimit: parameter.backoffLimit
				}
			}
		}
	}

	_s: *apply.$returns.value.status | {}
	_state: *_s.state | ""

	if apply.$returns.err == _|_ if _state == "FAILED" || _state == "ABANDONED" {
		fail: builtin.#Fail & {
			$params: message: "\(_what) \(_name) of \(parameter.deployment) \(_state)\([if _s.error != _|_ {": \(_s.error)"}, ""][0])"
		}
	}

	// The snapshot's path, once it has one: the step's output.
	if _state == "COMPLETED" if _s.path != _|_ {path: _s.path}

	_waiting: [
		if apply.$returns.err != _|_ {"Waiting to make \(_name): \(apply.$returns.err)"},
		if _state == "COMPLETED" {""},
		"Waiting for \(strings.ToLower(_what)) \(_name) of \(parameter.deployment): \([if _state != "" {_state}, "TRIGGER_PENDING"][0])",
	][0]

	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}

	parameter: {
		// +usage=The job to snapshot: a flink/v1alpha1/deployment or session-job component, by its name
		// +ui:label=Job
		// +ui:placeholder=fraud-detector
		deployment: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The job's kind: FlinkDeployment for a deployment component, FlinkSessionJob for a session-job
		// +ui:label=Kind
		kind: *"FlinkDeployment" | "FlinkSessionJob"
		// +usage=What to take: a savepoint, which a job can start from after an upgrade, or a checkpoint
		// +ui:label=Type
		// +ui:optionLabel=savepoint:Savepoint
		// +ui:optionLabel=checkpoint:Checkpoint
		type: *"savepoint" | "checkpoint"
		// +usage=Where to write the savepoint. Default: the deployment's savepointsDir
		// +ui:label=Path
		// +ui:placeholder=s3://flink/savepoints
		// +ui:showWhen=type == "savepoint"
		path?: string
		// +usage=The savepoint's format: CANONICAL, which any state backend reads, or NATIVE, quicker to take. Default: CANONICAL
		// +ui:advanced
		// +ui:label=Format
		// +ui:showWhen=type == "savepoint"
		formatType?: "CANONICAL" | "NATIVE"
		// +usage=Delete the savepoint's files when its FlinkStateSnapshot is deleted
		// +ui:advanced
		// +ui:label=Dispose On Delete
		// +ui:showWhen=type == "savepoint"
		disposeOnDelete: *false | bool
		// +usage=How many times the operator retries a snapshot that fails. Default: 0
		// +ui:advanced
		// +ui:label=Retries
		backoffLimit: *0 | int & >=0
		// +usage=The job's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: string
		// +usage=The Kubernetes cluster the job runs on. Default: the hub
		// +ui:advanced
		// +ui:label=Kubernetes Cluster
		// +ui:type=ClusterSelect
		cluster: *"" | string
	}
}
