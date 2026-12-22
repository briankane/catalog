package main

// The addon's admission policies over MySQL clusters, failing closed. The messages go inside CEL strings in single
// quotes, so they hold none themselves.

// The label the cluster component sets from its deletionProtection.
_protectionLabel: "mysql.oam.dev/deletion-protection"

// #DeletionProtection refuses deleting a PerconaServerMySQL labelled for it, in any namespace: a definition can't stop
// its own deletion.
#DeletionProtection: out: [{
	apiVersion: "admissionregistration.k8s.io/v1"
	kind:       "ValidatingAdmissionPolicy"
	metadata: name: "mysql-deletion-protection"
	spec: {
		failurePolicy: "Fail"
		matchConstraints: resourceRules: [{
			apiGroups: ["ps.percona.com"]
			apiVersions: ["*"]
			resources: ["perconaservermysqls"]
			operations: ["DELETE"]
		}]
		validations: [{
			expression:        "!(has(oldObject.metadata.labels) && '\(_protectionLabel)' in oldObject.metadata.labels && oldObject.metadata.labels['\(_protectionLabel)'] == 'true')"
			messageExpression: "'PerconaServerMySQL ' + oldObject.metadata.namespace + '/' + oldObject.metadata.name + ' is protected from deletion, as deleting it stops the database for every application that uses it. Set deletionProtection=false on its cluster component and apply that on its own, then delete it'"
		}]
	}
}, {
	apiVersion: "admissionregistration.k8s.io/v1"
	kind:       "ValidatingAdmissionPolicyBinding"
	metadata: name: "mysql-deletion-protection"
	spec: {
		policyName: "mysql-deletion-protection"
		validationActions: ["Deny"]
	}
}]

// #InUse refuses deleting the marker ConfigMap while a PerconaServerMySQL exists in any of namespaces, with each one as
// a parameter: it fails once per cluster found and passes when there are none. A binding reads one namespace, so there
// is one per namespace.
#InUse: {
	marker:    string
	namespace: string
	namespaces: [...string]
	out: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: marker
		spec: {
			failurePolicy: "Fail"
			paramKind: {apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQL"}
			matchConstraints: resourceRules: [{
				apiGroups: [""]
				apiVersions: ["v1"]
				resources: ["configmaps"]
				operations: ["DELETE"]
				resourceNames: [marker]
			}]
			validations: [{
				expression:        "false"
				messageExpression: "'PerconaServerMySQL ' + params.metadata.namespace + '/' + params.metadata.name + ' exists: the mysql addon runs the operator that manages it, and only the operator can shut it down cleanly. Delete the MySQL clusters first, then disable again'"
			}]
		}
	}, for ns in namespaces {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: "\(marker)-\(ns)"
		spec: {
			policyName: marker
			validationActions: ["Deny"]
			paramRef: {"namespace": ns, selector: {}, parameterNotFoundAction: "Allow"}
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": namespace
		}
	}]
}
