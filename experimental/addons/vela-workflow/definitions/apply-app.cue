import (
	"vela/op"
	"encoding/yaml"
)

"apply-app": {
	type: "workflow-step"
	annotations: "definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/workflow/main/examples/workflow-run/apply-applications.yaml"
	labels: scope:                                 "WorkflowRun"
	description: "Applies an Application, given inline or read from a ConfigMap, and waits until it runs at its latest generation."
}
template: {
	app: op.#Steps & {
		if parameter.data != _|_ {
			apply: op.#Apply & {
				value: parameter.data
			}
		}
		if parameter.ref != _|_ {
			if parameter.ref.type == "configMap" {
				cm: op.#Read & {
					value: {
						apiVersion: "v1"
						kind:       "ConfigMap"
						metadata: {
							name:      parameter.ref.name
							namespace: [if parameter.ref.namespace != _|_ {parameter.ref.namespace}, context.namespace][0]
						}
					}
				}
				template: cm.value.data[parameter.ref.key]
				apply: op.#Apply & {
					value: yaml.Unmarshal(template)
				}
			}
		}
	}
	// An Application just applied has no status yet: it waits for one, at the generation applied.
	let Applied = app.apply.value
	wait: op.#ConditionalWait & {
		continue: [if Applied.status != _|_ if Applied.status.status != _|_ if Applied.status.observedGeneration != _|_ {
			Applied.status.status == "running" && Applied.status.observedGeneration == Applied.metadata.generation
		}, false][0]
	}
	parameter: {
		// +usage=The Application to apply, as its manifest
		// +ui:label=Application
		data?: {...}
		// +usage=A ConfigMap holding the Application's manifest under one key
		// +ui:label=From a ConfigMap
		ref?: {
			// +usage=The ConfigMap's name
			name: string
			// +usage=The ConfigMap's namespace. Default: the run's
			namespace?: string
			// +usage=What holds the manifest. Only configMap is read
			type: *"configMap" | string
			// +usage=The key holding the manifest
			key: *"application" | string
		}
	}
}
