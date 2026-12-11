import "vela/test"

_vpol: {
	definition: "../crates/kyverno/v1alpha1/definitions/validating-policy"
	context: {name: "require-team", namespace: "shop"}
}

_teamLabel: {
	expression: "has(object.metadata.labels) && 'team' in object.metadata.labels"
	message:    "every Deployment needs a team label"
}

"a namespaced policy auditing Deployments in the Application's namespace": test.#ComponentRender & _vpol & {
	parameter: {
		resources: [{group: "apps", resource: "deployments"}]
		rules: [_teamLabel]
	}
	expect: output: {
		apiVersion: "policies.kyverno.io/v1"
		kind:       "NamespacedValidatingPolicy"
		metadata: {name: "require-team", namespace: "shop"}
		spec: {
			validationActions: ["Audit"] @exact()
			failurePolicy: "Fail"
			matchConstraints: {
				resourceRules: [{apiGroups: ["apps"], apiVersions: ["v1"], resources: ["deployments"], operations: ["CREATE", "UPDATE"]}] @exact()
				namespaceSelector?: _|_
			} @exact()
			validations: [{expression: _teamLabel.expression, message: _teamLabel.message}] @exact()
			evaluation: background: enabled: true
			autogen?:          _|_
			matchConditions?:  _|_
			variables?:        _|_
		} @exact()
	}
}

"scope cluster makes a ValidatingPolicy over every namespace, narrowed by a namespace selector": test.#ComponentRender & _vpol & {
	parameter: {
		scope: "cluster"
		resources: [{resource: "pods", operations: ["CREATE"]}]
		rules: [{expression: "object.spec.hostNetwork != true", message: "no host network"}]
		namespaceSelector: matchLabels: tier: "apps"
	}
	expect: output: {
		kind: "ValidatingPolicy"
		metadata: name: "require-team"
		spec: matchConstraints: {
			resourceRules: [{apiGroups: [""], apiVersions: ["v1"], resources: ["pods"], operations: ["CREATE"]}] @exact()
			namespaceSelector: matchLabels: tier: "apps"
		}
	}
}

"action Deny enforces, Warn warns": test.#ComponentRender & _vpol & {
	parameter: {resources: [{resource: "pods"}], rules: [_teamLabel], action: "Deny"}
	expect: output: spec: validationActions: ["Deny"] @exact()
}

"variables, matchConditions, failurePolicy Ignore, background off and native admission": test.#ComponentRender & _vpol & {
	parameter: {
		resources: [{resource: "pods"}]
		rules: [{expression: "variables.team != ''", messageExpression: "'team ' + variables.team"}]
		variables: [{name: "team", expression: "object.metadata.?labels.team.orValue('')"}]
		matchConditions: [{name: "not-system", expression: "!object.metadata.name.startsWith('system-')"}]
		failurePolicy: "Ignore"
		background:    false
		nativeAdmission: true
	}
	expect: output: spec: {
		failurePolicy: "Ignore"
		validations: [{expression: "variables.team != ''", messageExpression: "'team ' + variables.team", message?: _|_}] @exact()
		variables: [{name: "team", expression: "object.metadata.?labels.team.orValue('')"}] @exact()
		matchConditions: [{name: "not-system", expression: "!object.metadata.name.startsWith('system-')"}] @exact()
		evaluation: background: enabled: false
		autogen: validatingAdmissionPolicy: enabled: true
	}
}

"refuses a namespace selector on a namespaced policy": test.#ComponentRender & _vpol & {
	parameter: {resources: [{resource: "pods"}], rules: [_teamLabel], namespaceSelector: matchLabels: tier: "apps"}
	expect: error: =~"namespaceSelector needs scope cluster: a namespaced policy covers its own namespace alone"
}

"refuses a policy with no rules": test.#ComponentRender & _vpol & {
	parameter: {resources: [{resource: "pods"}], rules: []}
	expect: error: =~"rules"
}

"refuses a policy matching nothing": test.#ComponentRender & _vpol & {
	parameter: {resources: [], rules: [_teamLabel]}
	expect: error: =~"resources"
}

"refuses an empty expression": test.#ComponentRender & _vpol & {
	parameter: {resources: [{resource: "pods"}], rules: [{expression: ""}]}
	expect: error: =~"expression"
}

"refuses an action Kyverno doesn't know": test.#ComponentRender & _vpol & {
	parameter: {resources: [{resource: "pods"}], rules: [_teamLabel], action: "Enforce"}
	expect: error: =~"Enforce"
}

"refuses an operation Kubernetes doesn't send": test.#ComponentRender & _vpol & {
	parameter: {resources: [{resource: "pods", operations: ["APPLY"]}], rules: [_teamLabel]}
	expect: error: =~"APPLY"
}

_ready: conditionStatus: {
	ready: true
	conditions: [
		{type: "WebhookConfigured", status: "True", reason: "Succeeded", message: "Webhook configured.", lastTransitionTime: "2026-12-11T12:00:00Z"},
		{type: "RBACPermissionsGranted", status: "True", reason: "Succeeded", message: "Policy is ready for reporting.", lastTransitionTime: "2026-12-11T12:00:00Z"},
	]
	message: "skip generating ValidatingAdmissionPolicy: not enabled."
}

"healthy once Kyverno has its webhook up, saying what it does": test.#ComponentStatus & _vpol & {
	parameter: {resources: [{group: "apps", resource: "deployments"}, {resource: "pods"}], rules: [_teamLabel], action: "Deny"}
	observed: output: status: _ready
	expect: {
		healthy: true
		message: "Ready: denies deployments and pods breaking 1 rule"
		details: {scope: "namespace", action: "Deny", rules: "1"}
	}
}

"not healthy while a condition is false, with its message": test.#ComponentStatus & _vpol & {
	parameter: {resources: [{resource: "pods"}], rules: [_teamLabel]}
	observed: output: status: conditionStatus: {
		ready: false
		conditions: [{type: "WebhookConfigured", status: "False", reason: "Failed", message: "failed to compile: undeclared reference to 'objekt'", lastTransitionTime: "2026-12-11T12:00:00Z"}]
	}
	expect: {
		healthy: false
		message: "WebhookConfigured: failed to compile: undeclared reference to 'objekt'"
	}
}

"not healthy before Kyverno reports on it": test.#ComponentStatus & _vpol & {
	parameter: {resources: [{resource: "pods"}], rules: [_teamLabel]}
	observed: output: {}
	expect: {
		healthy: false
		message: "Waiting for Kyverno to take the policy"
	}
}
