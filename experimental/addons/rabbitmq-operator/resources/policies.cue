package main

// The addon's admission policies over RabbitMQ clusters, cluster-wide and failing closed, since only the live object
// knows what an update changes, and a definition can't stop its own deletion:
//
//   rabbitmq-deletion-protection   a RabbitmqCluster labelled rabbitmq.oam.dev/deletion-protection=true can't be
//                                  deleted, as deleting it deletes its volumes
//   rabbitmq-scale-safety          replicas can't go down but to 0, which the operator refuses only after the update
//   rabbitmq-version-skew          RabbitMQ moves up one minor at a time (3.13 to 4.0 across the major), never back
//
// and the in-use guard: its marker ConfigMap can't be deleted while a RabbitmqCluster exists in a namespace the
// operators run clusters in. Each is a definition of its own, so the runner's tests evaluate the CEL. The messages go
// inside CEL strings in single quotes, so they hold none themselves.

// #Policy is one ValidatingAdmissionPolicy with a binding that denies.
#Policy: {
	name: string
	rules: [...{...}]
	variables: *[] | [...{name: string, expression: string}]
	validations: [...{expression: string, messageExpression: string}]
	objects: [{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: "name": name
		spec: {
			failurePolicy: "Fail"
			matchConstraints: resourceRules: rules
			if len(variables) > 0 {"variables": variables}
			"validations": validations
		}
	}, {
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: "name": name
		spec: {
			policyName: name
			validationActions: ["Deny"]
		}
	}]
}

#Clusters: {
	operations: [...string]
	out: [{apiGroups: ["rabbitmq.com"], apiVersions: ["v1beta1"], resources: ["rabbitmqclusters"], "operations": operations}]
}

// The label the cluster component sets from its deletionProtection.
_protectionLabel: "rabbitmq.oam.dev/deletion-protection"

#Policies: {
	let Name = "'RabbitmqCluster ' + object.metadata.namespace + '/' + object.metadata.name"

	deletion: #Policy & {
		name: "rabbitmq-deletion-protection"
		rules: (#Clusters & {operations: ["DELETE"]}).out
		validations: [{
			expression:        "!(has(oldObject.metadata.labels) && '\(_protectionLabel)' in oldObject.metadata.labels && oldObject.metadata.labels['\(_protectionLabel)'] == 'true')"
			messageExpression: "'RabbitmqCluster ' + oldObject.metadata.namespace + '/' + oldObject.metadata.name + ' is protected from deletion, as deleting it deletes its volumes and every message on them. Set deletionProtection=false on its cluster component and apply that on its own, then delete it'"
		}]
	}

	// A RabbitmqCluster without replicas has the CRD's default, 1.
	let Replicas = {
		of:  string
		out: "(has(\(of).spec.replicas) ? \(of).spec.replicas : 1)"
	}
	scale: #Policy & {
		name: "rabbitmq-scale-safety"
		rules: (#Clusters & {operations: ["UPDATE"]}).out
		variables: [
			{name: "replicas", expression: (Replicas & {of: "object"}).out},
			{name: "old", expression: (Replicas & {of: "oldObject"}).out},
		]
		validations: [{
			expression:        "variables.replicas >= variables.old || variables.replicas == 0"
			messageExpression: "\(Name) + ' would go from ' + string(variables.old) + ' to ' + string(variables.replicas) + ' replicas: the operator scales RabbitMQ up only, as a node leaving takes its share of quorum queues and streams with it. Scale to 0 and back, or move the queues to a new, smaller cluster'"
		}]
	}

	// The major and minor of the image's tag, such as [4, 4] for rabbitmq:4.4.2-management, or [] for an image without
	// one: 1.x left image empty, and a digest says nothing.
	let Series = {
		of:  string
		v:   string
		out: [
			{name: "\(v)Ref", expression: "has(\(of).spec.image) ? \(of).spec.image.split('@')[0] : ''"},
			{name: "\(v)Tag", expression: "variables.\(v)Ref.split('/')[size(variables.\(v)Ref.split('/')) - 1]"},
			{name: v, expression: "variables.\(v)Tag.matches('^[^:]+:[0-9]+[.][0-9]+') ? [int(variables.\(v)Tag.split(':')[1].split('.')[0]), int(variables.\(v)Tag.split(':')[1].split('.')[1].find('^[0-9]+'))] : []"},
		]
	}
	skew: #Policy & {
		name: "rabbitmq-version-skew"
		rules: (#Clusters & {operations: ["UPDATE"]}).out
		variables: [
			for x in (Series & {of: "object", v: "series"}).out {x},
			for x in (Series & {of: "oldObject", v: "old"}).out {x},
			// Up one minor, or from 3.13 to 4.0, or not at all.
			{name: "allowed", expression: "size(variables.series) < 2 || size(variables.old) < 2 || variables.series == variables.old || (variables.series[0] == variables.old[0] && variables.series[1] == variables.old[1] + 1) || (variables.old == [3, 13] && variables.series == [4, 0])"},
		]
		validations: [{
			expression:        "variables.allowed"
			messageExpression: "\(Name) + ' would move RabbitMQ from ' + string(variables.old[0]) + '.' + string(variables.old[1]) + ' to ' + string(variables.series[0]) + '.' + string(variables.series[1]) + ((variables.series[0] < variables.old[0] || (variables.series[0] == variables.old[0] && variables.series[1] < variables.old[1])) ? ': RabbitMQ never moves back, as an older version cannot read what a newer one wrote' : ': RabbitMQ moves up one minor at a time, with every feature flag enabled before the next')"
		}]
	}

	out: [for o in deletion.objects {o}, for o in scale.objects {o}, for o in skew.objects {o}]
}

// #InUse refuses deleting the marker ConfigMap while a RabbitmqCluster exists in any of namespaces: a policy with each
// RabbitmqCluster as a parameter, so it fails once per cluster found and passes when there are none. A binding reads
// one namespace, so there is one per namespace.
#InUse: {
	marker:    string
	namespace: string
	namespaces: [...string]
	let Why = "the rabbitmq-operator addon runs the operator that manages it. Delete the RabbitMQ clusters first, after moving what they hold, then disable again"
	out: [
		{
			apiVersion: "admissionregistration.k8s.io/v1"
			kind:       "ValidatingAdmissionPolicy"
			metadata: name: "\(marker)-rabbitmqclusters"
			spec: {
				failurePolicy: "Fail"
				paramKind: {apiVersion: "rabbitmq.com/v1beta1", kind: "RabbitmqCluster"}
				matchConstraints: resourceRules: [{
					apiGroups: [""]
					apiVersions: ["v1"]
					resources: ["configmaps"]
					operations: ["DELETE"]
					resourceNames: [marker]
				}]
				validations: [{
					expression:        "false"
					messageExpression: "'RabbitmqCluster ' + params.metadata.namespace + '/' + params.metadata.name + ' exists: \(Why)'"
				}]
			}
		},
		for ns in namespaces {
			apiVersion: "admissionregistration.k8s.io/v1"
			kind:       "ValidatingAdmissionPolicyBinding"
			metadata: name: "\(marker)-rabbitmqclusters-\(ns)"
			spec: {
				policyName: "\(marker)-rabbitmqclusters"
				validationActions: ["Deny"]
				paramRef: {"namespace": ns, selector: {}, parameterNotFoundAction: "Allow"}
				matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": namespace
			}
		},
	]
}
