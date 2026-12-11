"validating-policy": {
	type:        "component"
	alias:       "Kyverno Validating Policy"
	description: "A Kyverno ValidatingPolicy: CEL rules every matching object must pass when it is written, audited, warned about or refused, in the Application's namespace or across the cluster."
	attributes: {
		// A ValidatingPolicy or a NamespacedValidatingPolicy, by scope.
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				isHealth: *context.output.status.conditionStatus.ready | false
				"""#
			customStatus: #"""
				import "strings"

				_s: *context.output.status.conditionStatus | {}
				_false: [for c in *_s.conditions | [] if c.status != "True" {"\(c.type): \(*c.message | c.reason)"}]
				_verb: {Audit: "audits", Deny: "denies", Warn: "warns on"}
				_spec: *context.output.spec | {}
				_what: [for r in *_spec.matchConstraints.resourceRules | [] for x in r.resources {x}]
				_rules: len(*_spec.validations | [])
				_action: (*_spec.validationActions | ["Audit"])[0]
				message: [
					if len(_false) > 0 {_false[0]},
					if *_s.ready | false {"Ready: \(_verb[_action]) \(strings.Join(_what, " and ")) breaking \(_rules) \([if _rules == 1 {"rule"}, "rules"][0])"},
					"Waiting for Kyverno to take the policy",
				][0]
				"""#
			details: #"""
				scope: [if context.output.kind == "ValidatingPolicy" {"cluster"}, "namespace"][0]
				action: (*context.output.spec.validationActions | ["Audit"])[0]
				rules: "\(len(*context.output.spec.validations | []))"
				"""#
		}
	}
}

template: {
	errs: [
		if parameter.namespaceSelector != _|_ if parameter.scope == "namespace" {
			"namespaceSelector needs scope cluster: a namespaced policy covers its own namespace alone"
		},
	]

	output: {
		apiVersion: "policies.kyverno.io/v1"
		kind: [if parameter.scope == "cluster" {"ValidatingPolicy"}, "NamespacedValidatingPolicy"][0]
		metadata: {
			name: context.name
			if parameter.scope == "namespace" {namespace: context.namespace}
		}
		spec: {
			validationActions: [parameter.action]
			failurePolicy: parameter.failurePolicy
			matchConstraints: {
				resourceRules: [for r in parameter.resources {
					apiGroups: [r.group]
					apiVersions: [r.version]
					resources: [r.resource]
					operations: r.operations
				}]
				if parameter.namespaceSelector != _|_ if parameter.scope == "cluster" {namespaceSelector: parameter.namespaceSelector}
			}
			if parameter.matchConditions != _|_ {matchConditions: parameter.matchConditions}
			if parameter.variables != _|_ {variables: parameter.variables}
			validations: [for r in parameter.rules {
				expression: r.expression
				if r.message != _|_ {message: r.message}
				if r.messageExpression != _|_ {messageExpression: r.messageExpression}
			}]
			evaluation: background: enabled: parameter.background
			if parameter.nativeAdmission {autogen: validatingAdmissionPolicy: enabled: true}
		}
	}

	parameter: {
		// +usage=namespace makes a NamespacedValidatingPolicy covering the Application's namespace alone; cluster makes a ValidatingPolicy covering every namespace Kyverno checks
		// +ui:label=Scope
		scope: *"namespace" | "cluster"
		// +usage=The kinds the policy checks, by API group, version and plural resource name. A rule on pods covers the Deployments, StatefulSets, DaemonSets, Jobs and CronJobs that make them too
		// +ui:label=Resources
		// +ui:rowKey=resource
		// +ui:itemLabel=resource
		resources: [_, ...] & [...{
			// +usage=API group, empty for the core group (pods, services, configmaps). Default: the core group
			// +ui:label=API Group
			// +ui:placeholder=apps
			group: *"" | string
			// +usage=API version. Default: v1
			// +ui:label=Version
			version: *"v1" | string
			// +usage=Plural resource name, such as pods or deployments
			// +ui:label=Resource
			// +ui:placeholder=deployments
			resource: =~"^[a-z0-9*][a-z0-9.*/-]*$"
			// +usage=The writes checked. Default: CREATE and UPDATE
			// +ui:label=Operations
			operations: *["CREATE", "UPDATE"] | [...("CREATE" | "UPDATE" | "DELETE" | "CONNECT" | "*")]
		}]
		// +usage=CEL expressions an object must make true, each with the message shown when it doesn't. object is the object written, oldObject what it replaces
		// +ui:label=Rules
		// +ui:itemLabel=message
		rules: [_, ...] & [...{
			// +usage=A CEL expression that is true for an object that passes, such as has(object.metadata.labels.team)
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
		// +usage=Audit records a failing object in the policy reports and lets it through; Deny refuses it; Warn lets it through with a warning to whoever wrote it
		// +ui:label=Action
		action: *"Audit" | "Deny" | "Warn"
		// +usage=What happens to a write when Kyverno can't evaluate the policy, such as while it isn't running: Fail refuses it, Ignore lets it through
		// +ui:label=Failure Policy
		// +ui:advanced
		failurePolicy: *"Fail" | "Ignore"
		// +usage=Check objects already in the cluster too, in Kyverno's background scans, and report those that fail
		// +ui:label=Background
		// +ui:advanced
		background: *true | bool
		// +usage=With scope cluster, the namespaces covered, by their labels. Default: every namespace Kyverno checks
		// +ui:label=Namespace Selector
		// +ui:advanced
		namespaceSelector?: {
			// +usage=Labels a namespace must have
			// +ui:label=Match Labels
			matchLabels?: [string]: string
			// +usage=Label rules a namespace must meet
			// +ui:label=Match Expressions
			matchExpressions?: [...{
				// +usage=Label to match
				key: string
				// +usage=How the label is matched
				operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
				// +usage=Values for In and NotIn
				values?: [...string]
			}]
		}
		// +usage=CEL conditions an object must meet for the policy to check it at all
		// +ui:label=Match Conditions
		// +ui:advanced
		// +ui:rowKey=name
		matchConditions?: [...{
			// +usage=Name of the condition
			name: string
			// +usage=A CEL expression, true for an object the policy checks
			expression: string
		}]
		// +usage=Named CEL expressions the rules read by name under variables, such as variables.team
		// +ui:label=Variables
		// +ui:advanced
		// +ui:rowKey=name
		variables?: [...{
			// +usage=Name the rules read it by
			name: =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
			// +usage=The CEL expression
			expression: string
		}]
		// +usage=Have the API server check the policy itself, as a ValidatingAdmissionPolicy Kyverno generates, rather than Kyverno's webhook. The addon's excludeNamespaces don't reach it: narrow it with matchConditions or a namespace selector
		// +ui:label=Native Admission
		// +ui:advanced
		nativeAdmission: *false | bool
	}
}
