import (
	"list"
	"vela/op"
)

"addon-operation": {
	type: "workflow-step"
	annotations: "definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/catalog/master/examples/vela-workflow/observability.yaml"
	labels: scope:                                 "WorkflowRun"
	description: "Enables, upgrades or disables a KubeVela addon, running the vela CLI in a Job in vela-system, and fails after the Job fails three times."
}
template: {
	job: op.#Apply & {
		value: {
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {
				name:      context.name + "-" + context.stepSessionID
				namespace: "vela-system"
				labels: {
					"enable-addon.oam.dev":     context.name
					"workflow.oam.dev/name":    context.name
					"workflow.oam.dev/session": context.stepSessionID
				}
				annotations: "workflowrun.oam.dev/step": context.stepName
			}
			spec: {
				backoffLimit: 3
				template: {
					metadata: {
						labels: {
							"workflow.oam.dev/name":    context.name
							"workflow.oam.dev/session": context.stepSessionID
						}
						annotations: "workflow.oam.dev/step": context.stepName
					}
					spec: {
						containers: [{
							name:  parameter.addonName + "-enable-job"
							image: parameter.image
							command: list.Concat([["vela", "addon", parameter.operation, parameter.addonName], [if parameter.args != _|_ for a in parameter.args {a}]])
						}]
						restartPolicy:  "Never"
						serviceAccount: parameter.serviceAccountName
					}
				}
			}
		}
	}

	log: op.#Log & {
		source: resources: [{labelSelector: {
			"workflow.oam.dev/name":    context.name
			"workflow.oam.dev/session": context.stepSessionID
		}}]
	}

	fail: op.#Steps & {
		if job.value.status != _|_ if job.value.status.failed != _|_ {
			if job.value.status.failed > 2 {
				breakWorkflow: op.#Fail & {
					message: "enable addon failed"
				}
			}
		}
	}

	wait: op.#ConditionalWait & {
		continue: [if job.value.status != _|_ if job.value.status.succeeded != _|_ {job.value.status.succeeded > 0}, false][0]
	}

	parameter: {
		// +usage=The addon's name
		// +ui:label=Addon
		addonName: string
		// +usage=More arguments for vela addon, such as --version=1.0.0 or key=value parameters
		// +ui:label=Arguments
		args?: [...string]
		// +usage=The vela CLI image to run. Use the version of KubeVela on the cluster: an older CLI can't read addons written for a newer KubeVela
		image: *"oamdev/vela-cli:v1.12.0" | string
		// +usage=What to do with the addon
		operation: *"enable" | "upgrade" | "disable"
		// +usage=The ServiceAccount the Job runs as, in vela-system. Default: KubeVela's own, which can enable any addon
		// +ui:label=Service account
		serviceAccountName: *"kubevela-vela-core" | string
	}
}
