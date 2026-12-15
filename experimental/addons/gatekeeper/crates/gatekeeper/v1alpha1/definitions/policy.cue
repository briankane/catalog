import "strings"

policy: {
	type:        "component"
	alias:       "Gatekeeper Constraint Template"
	description: "A Gatekeeper ConstraintTemplate of your own: a policy in CEL or Rego, and the kind of constraint it makes, which the gatekeeper/v1alpha1/constraint component then applies where it should hold. Cluster scoped, named the kind in lower case."
	attributes: {
		workload: definition: {
			apiVersion: "templates.gatekeeper.sh/v1"
			kind:       "ConstraintTemplate"
		}
		workload: type: "constrainttemplates.templates.gatekeeper.sh"
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				_pods: *_s.byPod | []
				isHealth: (*_s.created | false) && len(_pods) > 0 && len([for p in _pods for e in *p.errors | [] {e}]) == 0
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_pods: *_s.byPod | []
				_errs: [for p in _pods for e in *p.errors | [] {e.message}]
				message: [
					if len(_errs) > 0 {_errs[0]},
					if (*_s.created | false) && len(_pods) > 0 {"Ready: \(context.output.spec.crd.spec.names.kind), compiled by \(len(_pods)) Gatekeeper \([if len(_pods) == 1 {"pod"}, "pods"][0])"},
					"Waiting for Gatekeeper to compile the template",
				][0]
				"""#
			details: #"""
				_s: *context.output.status | {}
				$vap: [for p in *_s.byPod | [] if p.vapGenerationStatus != _|_ {p.vapGenerationStatus.state}]
				kind: context.output.spec.crd.spec.names.kind
				engine: [if context.output.spec.targets[0].code != _|_ {"CEL"}, "Rego"][0]
				vap: [if len($vap) > 0 {$vap[0]}, "none"][0]
				"""#
		}
	}
}

template: {
	errs: [if parameter.engine.cel == _|_ if parameter.engine.rego == _|_ {"engine needs the policy, in cel or in rego"}]

	output: {
		apiVersion: "templates.gatekeeper.sh/v1"
		kind:       "ConstraintTemplate"
		metadata: name: strings.ToLower(parameter.kind)
		spec: {
			crd: spec: {
				names: kind: parameter.kind
				if parameter.parameters != _|_ {validation: openAPIV3Schema: parameter.parameters}
			}
			targets: [{
				target: "admission.k8s.gatekeeper.sh"
				if parameter.engine.cel != _|_ {
					let C = parameter.engine.cel
					code: [{
						engine: "K8sNativeValidation"
						source: {
							validations: [for v in C.validations {
								expression: v.expression
								if v.message != _|_ {message: v.message}
								if v.messageExpression != _|_ {messageExpression: v.messageExpression}
							}]
							if C.variables != _|_ {variables: C.variables}
							if C.generateVAP != _|_ {generateVAP: C.generateVAP}
						}
					}]
				}
				if parameter.engine.rego != _|_ {
					rego: parameter.engine.rego.source
					if parameter.engine.rego.libs != _|_ {libs: parameter.engine.rego.libs}
				}
			}]
		}
	}

	parameter: {
		// +usage=The kind of constraint the template makes, in PascalCase, such as K8sNoLatest. The template is named it in lower case, and the gatekeeper/v1alpha1/constraint component names it to apply the policy
		// +ui:label=Kind
		// +ui:placeholder=K8sNoLatest
		kind: =~"^[A-Z][A-Za-z0-9]*$"
		// +usage=The OpenAPI v3 schema of the parameters a constraint passes, as an object with properties. Leave unset for a template that takes none
		// +ui:label=Parameters Schema
		// +ui:type=YAML
		// +ui:advanced
		parameters?: {...}
		// +usage=The policy, in CEL or in Rego
		// +ui:label=Engine
		// +ui:oneOf
		engine: close({
			// +usage=CEL validations, as a ValidatingAdmissionPolicy writes them. object is the object written, oldObject what it replaces, variables.params the constraint's parameters, and variables.anyObject whichever of the two is set
			// +ui:label=CEL
			cel: close({
				// +usage=CEL expressions an object must make true, each with the message shown when it doesn't
				// +ui:label=Validations
				// +ui:itemLabel=message
				validations: [_, ...] & [...{
					// +usage=A CEL expression that is true for an object that passes, such as !object.spec.containers.exists(c, c.image.endsWith(':latest'))
					// +ui:label=Expression
					// +ui:type=TextArea
					expression: =~"[^\\s]"
					// +usage=What the user is told when the expression is false
					// +ui:label=Message
					message?: string
					// +usage=A CEL expression building the message, in place of message
					// +ui:label=Message Expression
					// +ui:advanced
					messageExpression?: string
				}]
				// +usage=Named CEL expressions the validations read under variables, such as variables.containers
				// +ui:label=Variables
				// +ui:advanced
				// +ui:itemLabel=name
				variables?: [...{
					// +usage=Name the validations read it by
					name: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
					// +usage=The CEL expression
					expression: string
				}]
				// +usage=Have the API server enforce the template itself, as a ValidatingAdmissionPolicy Gatekeeper generates, with a binding per constraint. Default: Gatekeeper's, on from 3.24. The API server then enforces it while Gatekeeper is down, and after the addon is disabled if the template is left behind
				// +ui:label=Generate VAP
				// +ui:advanced
				generateVAP?: bool
			})
		}) | close({
			// +usage=A Rego policy: package and violation rules, as Gatekeeper's templates write them
			// +ui:label=Rego
			rego: close({
				// +usage=The Rego source, starting with its package line, with violation rules returning msg
				// +ui:label=Source
				// +ui:type=TextArea
				source: =~"[^\\s]"
				// +usage=Rego libraries the source imports, each a module of its own under package lib
				// +ui:label=Libraries
				// +ui:advanced
				libs?: [...string]
			})
		})
	}
}
