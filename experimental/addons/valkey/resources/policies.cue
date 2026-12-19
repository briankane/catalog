package main

// #InUse refuses deleting the marker ConfigMap while a Valkey or a ValkeyUser exists in any of namespaces: a policy
// per kind, with each object of that kind as a parameter, so it fails once per object found and passes when there are
// none. A binding reads one namespace, so there is one per namespace and kind.
#InUse: {
	marker:    string
	namespace: string
	namespaces: [...string]
	// Why goes inside a CEL string in single quotes, so it holds none itself.
	let Why = "the valkey addon runs the operator that manages it, and only the operator finalizes it. Delete the Valkey components first, then disable again"
	let Kinds = [{kind: "Valkey", plural: "valkeys"}, {kind: "ValkeyUser", plural: "valkeyusers"}]
	out: [
		for k in Kinds {
			apiVersion: "admissionregistration.k8s.io/v1"
			kind:       "ValidatingAdmissionPolicy"
			metadata: name: "\(marker)-\(k.plural)"
			spec: {
				failurePolicy: "Fail"
				paramKind: {apiVersion: "hyperspike.io/v1", kind: k.kind}
				matchConstraints: resourceRules: [{
					apiGroups: [""]
					apiVersions: ["v1"]
					resources: ["configmaps"]
					operations: ["DELETE"]
					resourceNames: [marker]
				}]
				validations: [{
					expression:        "false"
					messageExpression: "'\(k.kind) ' + params.metadata.namespace + '/' + params.metadata.name + ' exists: \(Why)'"
				}]
			}
		},
		for k in Kinds for ns in namespaces {
			apiVersion: "admissionregistration.k8s.io/v1"
			kind:       "ValidatingAdmissionPolicyBinding"
			metadata: name: "\(marker)-\(k.plural)-\(ns)"
			spec: {
				policyName: "\(marker)-\(k.plural)"
				validationActions: ["Deny"]
				paramRef: {"namespace": ns, selector: {}, parameterNotFoundAction: "Allow"}
				matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": namespace
			}
		},
	]
}
