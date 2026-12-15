import "vela/test"

_con: {
	definition: "../crates/gatekeeper/v1alpha1/definitions/constraint"
	context: {name: "platform-require-team", namespace: "platform"}
}

_labels: {
	definition: "../crates/gatekeeper/v1alpha1/definitions/labels"
	context: {name: "platform-require-team", namespace: "platform"}
}

_deployments: [{apiGroups: ["apps"], kinds: ["Deployment"]}]

"a constraint of any template's kind, cluster scoped, named by the component, denying by default": test.#ComponentRender & _con & {
	parameter: {
		kind: "K8sNoLatest"
		match: kinds: [{kinds: ["Pod"]}]
	}
	expect: output: {
		apiVersion: "constraints.gatekeeper.sh/v1beta1"
		kind:       "K8sNoLatest"
		metadata: {name: "platform-require-team", namespace?: _|_}
		spec: {
			enforcementAction: "deny"
			match: {kinds: [{apiGroups: [""], kinds: ["Pod"]}] @exact()} @exact()
			parameters?: _|_
		} @exact()
	}
}

"every match field and the template's parameters as written": test.#ComponentRender & _con & {
	parameter: {
		kind:              "K8sRequiredLabels"
		enforcementAction: "dryrun"
		match: {
			kinds: _deployments
			scope: "Namespaced"
			namespaces: ["shop-*"]
			excludedNamespaces: ["shop-sandbox"]
			labelSelector: matchLabels: tier: "web"
			namespaceSelector: matchExpressions: [{key: "team", operator: "Exists"}]
		}
		parameters: labels: [{key: "team"}]
	}
	expect: output: spec: {
		enforcementAction: "dryrun"
		match: {
			kinds: _deployments
			scope: "Namespaced"
			namespaces: ["shop-*"]
			excludedNamespaces: ["shop-sandbox"]
			labelSelector: matchLabels: tier: "web"
			namespaceSelector: matchExpressions: [{key: "team", operator: "Exists"}]
		} @exact()
		parameters: labels: [{key: "team"}]
	}
}

"warn lets the write through with a warning": test.#ComponentRender & _con & {
	parameter: {kind: "K8sNoLatest", enforcementAction: "warn", match: kinds: [{kinds: ["Pod"]}]}
	expect: output: spec: enforcementAction: "warn"
}

"refuses a constraint over no kinds, which would match every object": test.#ComponentRender & _con & {
	parameter: {kind: "K8sNoLatest", match: kinds: []}
	expect: error: =~"kinds"
}

"refuses a kinds entry naming no kind": test.#ComponentRender & _con & {
	parameter: {kind: "K8sNoLatest", match: kinds: [{apiGroups: ["apps"], kinds: []}]}
	expect: error: =~"kinds"
}

"refuses an action Gatekeeper doesn't know": test.#ComponentRender & _con & {
	parameter: {kind: "K8sNoLatest", enforcementAction: "audit", match: kinds: [{kinds: ["Pod"]}]}
	expect: error: =~"audit"
}

"refuses a kind that isn't a template's": test.#ComponentRender & _con & {
	parameter: {kind: "k8snolatest", match: kinds: [{kinds: ["Pod"]}]}
	expect: error: =~"k8snolatest"
}

"a library component renders its template's kind with typed parameters": test.#ComponentRender & _labels & {
	parameter: {
		match: kinds: _deployments
		labels: [{key: "team", allowedRegex: "^[a-z]+$"}]
		message: "every Deployment needs a team"
	}
	expect: output: {
		apiVersion: "constraints.gatekeeper.sh/v1beta1"
		kind:       "K8sRequiredLabels"
		metadata: name: "platform-require-team"
		spec: {
			enforcementAction: "deny"
			match: kinds: _deployments
			parameters: {
				labels: [{key: "team", allowedRegex: "^[a-z]+$"}] @exact()
				message: "every Deployment needs a team"
			} @exact()
		} @exact()
	}
}

"a library component matches its sample's kinds by default": test.#ComponentRender & _labels & {
	parameter: labels: [{key: "team"}]
	expect: output: spec: match: kinds: [{apiGroups: [""], kinds: ["Namespace"]}] @exact()
}

"refuses a library parameter the template's schema doesn't have": test.#ComponentRender & _labels & {
	parameter: {labels: [{key: "team"}], lables: [{key: "team"}]}
	expect: error: =~"lables"
}

"refuses a library parameter of the wrong type": test.#ComponentRender & _labels & {
	parameter: labels: [{key: 7}]
	expect: error: =~"key"
}

_pod: {
	id:                 string
	constraintUID:      "9b2e"
	observedGeneration: 1
	operations: ["audit", "status", "webhook"]
	enforced: true
}

"healthy once every pod enforces it, with the last audit's count and first violation": test.#ComponentStatus & _con & {
	parameter: {kind: "K8sRequiredLabels", match: kinds: _deployments}
	observed: output: status: {
		auditTimestamp: "2026-12-15T12:00:00Z"
		totalViolations: 3
		violations: [{enforcementAction: "deny", group: "apps", version: "v1", kind: "Deployment", namespace: "shop", name: "cart", message: "you must provide labels: {\"team\"}"}]
		byPod: [_pod & {id: "gatekeeper-audit-6d4f"}, _pod & {id: "gatekeeper-controller-manager-7b9c"}]
	}
	expect: {
		healthy: true
		message: "Denying; the last audit found 3 violations"
		details: {
			kind:           "K8sRequiredLabels"
			action:         "deny"
			violations:     "3"
			audited:        "2026-12-15T12:00:00Z"
			firstViolation: "Deployment shop/cart: you must provide labels: {\"team\"}"
		}
	}
}

"dry run says so, and a cluster-scoped violation names no namespace": test.#ComponentStatus & _con & {
	parameter: {kind: "K8sRequiredLabels", enforcementAction: "dryrun", match: kinds: [{kinds: ["Namespace"]}]}
	observed: output: status: {
		auditTimestamp: "2026-12-15T12:00:00Z"
		totalViolations: 1
		violations: [{enforcementAction: "dryrun", group: "", version: "v1", kind: "Namespace", name: "shop", message: "you must provide labels: {\"team\"}"}]
		byPod: [_pod & {id: "gatekeeper-audit-6d4f"}]
	}
	expect: {
		healthy: true
		message: "Dry run; the last audit found 1 violation"
		details: firstViolation: "Namespace shop: you must provide labels: {\"team\"}"
	}
}

"healthy with no audit yet, and none found reads as none": test.#ComponentStatus & _con & {
	parameter: {kind: "K8sNoLatest", enforcementAction: "warn", match: kinds: [{kinds: ["Pod"]}]}
	observed: output: status: byPod: [_pod & {id: "gatekeeper-controller-manager-7b9c"}]
	expect: {
		healthy: true
		message: "Warning; not audited yet"
		details: {violations: "0", audited: "never", firstViolation: "none"}
	}
}

"not healthy with a pod's error": test.#ComponentStatus & _con & {
	parameter: {kind: "K8sNoLatest", match: kinds: [{kinds: ["Pod"]}]}
	observed: output: status: byPod: [_pod & {id: "gatekeeper-audit-6d4f", enforced: false, errors: [{code: "invalid_constraint", message: "parameters: labels: Invalid type"}]}]
	expect: {
		healthy: false
		message: "parameters: labels: Invalid type"
	}
}

"not healthy while a pod hasn't taken it": test.#ComponentStatus & _con & {
	parameter: {kind: "K8sNoLatest", match: kinds: [{kinds: ["Pod"]}]}
	observed: output: status: byPod: [_pod & {id: "gatekeeper-audit-6d4f", enforced: false}]
	expect: {
		healthy: false
		message: "Waiting for Gatekeeper to enforce the constraint"
	}
}

"not healthy before Gatekeeper reports on it": test.#ComponentStatus & _con & {
	parameter: {kind: "K8sNoLatest", match: kinds: [{kinds: ["Pod"]}]}
	observed: output: {}
	expect: {
		healthy: false
		message: "Waiting for Gatekeeper to enforce the constraint"
	}
}

"a library component waiting names the library entry its template comes from": test.#ComponentStatus & _labels & {
	parameter: labels: [{key: "team"}]
	observed: output: {}
	expect: {
		healthy: false
		message: "Waiting for Gatekeeper to enforce the constraint. Its template is k8srequiredlabels, from the addon's library.templates"
	}
}
