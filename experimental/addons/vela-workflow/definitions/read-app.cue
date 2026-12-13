import (
	"vela/op"
	"strings"
)

"read-app": {
	type: "workflow-step"
	annotations: "definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/workflow/main/examples/workflow-run/apply-applications.yaml"
	labels: scope:                                 "WorkflowRun"
	description: "Reads an Application into the step's outputs, for later steps to use."
}
template: {
	read: op.#Read & {
		value: {
			apiVersion: "core.oam.dev/v1beta1"
			kind:       "Application"
			metadata: {
				name:      parameter.name
				namespace: [if parameter.namespace != _|_ {parameter.namespace}, context.namespace][0]
			}
		}
	}
	message: op.#Steps & {
		if read.err != _|_ {
			if strings.Contains(read.err, "not found") {
				msg: op.#Message & {
					message: "Application not found"
				}
			}
		}
		if read.err == _|_ {
			msg: op.#Message & {
				message: "Application read successfully"
			}
		}
	}
	parameter: {
		// +usage=The Application's name
		name: string
		// +usage=The Application's namespace. Default: the run's
		namespace?: string
	}
}
