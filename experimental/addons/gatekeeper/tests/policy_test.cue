import "vela/test"

_tpl: {
	definition: "../crates/gatekeeper/v1alpha1/definitions/template"
	context: {name: "no-latest", namespace: "platform"}
}

_noLatest: {
	kind: "K8sNoLatest"
	engine: cel: validations: [{
		expression: "variables.containers.all(c, !c.image.endsWith(':latest'))"
		message:    "images must not use the latest tag"
	}]
}

"a CEL template, named the lowercased kind, with no parameters": test.#ComponentRender & _tpl & {
	parameter: _noLatest
	expect: output: {
		apiVersion: "templates.gatekeeper.sh/v1"
		kind:       "ConstraintTemplate"
		metadata: {name: "k8snolatest", namespace?: _|_}
		spec: {
			crd: spec: {names: kind: "K8sNoLatest", validation?: _|_} @exact()
			targets: [{
				target: "admission.k8s.gatekeeper.sh"
				code: [{
					engine: "K8sNativeValidation"
					source: {
						validations: [_noLatest.engine.cel.validations[0]] @exact()
						variables?:   _|_
						generateVAP?: _|_
					} @exact()
				}] @exact()
				rego?: _|_
				libs?: _|_
			}] @exact()
		} @exact()
	}
}

"CEL variables, a message expression and VAP generation": test.#ComponentRender & _tpl & {
	parameter: {
		kind: "K8sNoLatest"
		engine: cel: {
			variables: [{name: "containers", expression: "object.spec.containers"}]
			validations: [{expression: "variables.containers.all(c, !c.image.endsWith(':latest'))", messageExpression: "'no latest in ' + object.metadata.name"}]
			generateVAP: false
		}
	}
	expect: output: spec: targets: [{code: [{source: {
		variables: [{name: "containers", expression: "object.spec.containers"}] @exact()
		validations: [{expression: =~"latest", messageExpression: "'no latest in ' + object.metadata.name", message?: _|_}] @exact()
		generateVAP: false
	}}]}]
}

"a Rego template with libs and a parameters schema": test.#ComponentRender & _tpl & {
	parameter: {
		kind: "K8sAllowedPorts"
		parameters: {
			type: "object"
			properties: ports: {type: "array", items: type: "integer"}
		}
		engine: rego: {
			source: """
				package k8sallowedports

				violation[{"msg": "port not allowed"}] { false }
				"""
			libs: ["package lib.helpers"]
		}
	}
	expect: output: {
		metadata: name: "k8sallowedports"
		spec: {
			crd: spec: {
				names: kind: "K8sAllowedPorts"
				validation: openAPIV3Schema: {type: "object", properties: ports: {type: "array", items: type: "integer"}}
			}
			targets: [{
				target: "admission.k8s.gatekeeper.sh"
				rego:   =~"^package k8sallowedports"
				libs: ["package lib.helpers"] @exact()
				code?: _|_
			}] @exact()
		}
	}
}

"refuses a kind Gatekeeper can't name a CRD after": test.#ComponentRender & _tpl & {
	parameter: _noLatest & {kind: "k8s-no-latest"}
	expect: error: =~"k8s-no-latest"
}

"refuses a template with no engine": test.#ComponentRender & _tpl & {
	parameter: kind: "K8sNoLatest"
	expect: error: =~"engine"
}

"refuses both engines at once": test.#ComponentRender & _tpl & {
	parameter: _noLatest & {engine: rego: source: "package x"}
	expect: error: =~"engine"
}

"refuses a CEL template with no validations": test.#ComponentRender & _tpl & {
	parameter: {kind: "K8sNoLatest", engine: cel: validations: []}
	expect: error: =~"validations"
}

"refuses an empty Rego source": test.#ComponentRender & _tpl & {
	parameter: {kind: "K8sNoLatest", engine: rego: source: "  "}
	expect: error: =~"source"
}

"refuses VAP generation for a Rego template, which only CEL compiles to": test.#ComponentRender & _tpl & {
	parameter: {kind: "K8sNoLatest", engine: rego: {source: "package x", generateVAP: true}}
	expect: error: =~"generateVAP"
}

_pod: {
	id:                 string
	observedGeneration: 1
	operations: ["audit", "status", "webhook"]
	templateUID: "4c1e"
}

"healthy once every Gatekeeper pod compiled it": test.#ComponentStatus & _tpl & {
	parameter: _noLatest
	observed: output: status: {
		created: true
		byPod: [_pod & {id: "gatekeeper-audit-6d4f"}, _pod & {id: "gatekeeper-controller-manager-7b9c", vapGenerationStatus: {state: "generated", observedGeneration: 1}}]
	}
	expect: {
		healthy: true
		message: "Ready: K8sNoLatest, compiled by 2 Gatekeeper pods"
		details: {kind: "K8sNoLatest", engine: "CEL", vap: "generated"}
	}
}

"a Rego template says so, and has no VAP": test.#ComponentStatus & _tpl & {
	parameter: {kind: "K8sAllowedPorts", engine: rego: source: "package k8sallowedports"}
	observed: output: status: {created: true, byPod: [_pod & {id: "gatekeeper-audit-6d4f"}]}
	expect: {
		healthy: true
		message: "Ready: K8sAllowedPorts, compiled by 1 Gatekeeper pod"
		details: {kind: "K8sAllowedPorts", engine: "Rego", vap: "none"}
	}
}

"not healthy with a pod's compile error": test.#ComponentStatus & _tpl & {
	parameter: {kind: "K8sAllowedPorts", engine: rego: source: "package k8sallowedports"}
	observed: output: status: {
		created: true
		byPod: [_pod & {id: "gatekeeper-audit-6d4f", errors: [{code: "ingest_error", message: "Could not ingest Rego: 1 error occurred: k8sallowedports:3: rego_parse_error: unexpected } token"}]}]
	}
	expect: {
		healthy: false
		message: "Could not ingest Rego: 1 error occurred: k8sallowedports:3: rego_parse_error: unexpected } token"
	}
}

"not healthy before Gatekeeper has made its CRD": test.#ComponentStatus & _tpl & {
	parameter: _noLatest
	observed: output: {}
	expect: {
		healthy: false
		message: "Waiting for Gatekeeper to compile the template"
	}
}
