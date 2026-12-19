package main

// The addon's admission policies over Vitess clusters, cluster-wide and failing closed, since only the live object
// knows what an update changes, and a definition can't stop its own deletion:
//
//   vitess-deletion-protection   a VitessCluster labelled vitess.oam.dev/deletion-protection=true can't be deleted
//   vitess-partition-safety      a keyspace can't change its partitioning in place, which drops its data
//   vitess-version-skew          Vitess moves up one major at a time, never back, within the operator's pair, and
//                                MySQL 8.0 moves to 8.4 only once prepared
//
// and the in-use guard: its marker ConfigMap can't be deleted while a VitessCluster or an EtcdLockserver exists in a
// namespace the operator runs clusters in. Each is a definition of its own, so the runner's tests evaluate the CEL.
// The messages go inside CEL strings in single quotes, so they hold none themselves.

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
	out: [{apiGroups: ["planetscale.com"], apiVersions: ["v2"], resources: ["vitessclusters"], "operations": operations}]
}

// The label the cluster component sets from its deletionProtection.
_protectionLabel: "vitess.oam.dev/deletion-protection"

// The annotation the cluster component sets once MySQL 8.0 is prepared for 8.4.
_preparedAnnotation: "vitess.oam.dev/mysql-84-prepared"

#Policies: {
	// vitess is the Vitess major the addon's operator runs, or 0 where the addon runs none, which pairs nothing.
	vitess: int

	let Name = "'VitessCluster ' + object.metadata.namespace + '/' + object.metadata.name"

	deletion: #Policy & {
		name: "vitess-deletion-protection"
		rules: (#Clusters & {operations: ["DELETE"]}).out
		validations: [{
			expression:        "!(has(oldObject.metadata.labels) && '\(_protectionLabel)' in oldObject.metadata.labels && oldObject.metadata.labels['\(_protectionLabel)'] == 'true')"
			messageExpression: "'VitessCluster ' + oldObject.metadata.namespace + '/' + oldObject.metadata.name + ' is protected from deletion, as deleting it deletes every tablet volume and the data on it. Set deletionProtection=false on its cluster component and apply that on its own, then delete it'"
		}]
	}

	// A partitioning is the same when its equal parts and hex width are, or its custom shards' key ranges are.
	let Same = "(has(op.equal) && has(np.equal) && op.equal.parts == np.equal.parts && (has(op.equal.hexWidth) ? op.equal.hexWidth : 0) == (has(np.equal.hexWidth) ? np.equal.hexWidth : 0)) || (has(op.custom) && has(np.custom) && op.custom.shards.map(s, s.keyRange) == np.custom.shards.map(s, s.keyRange))"
	partition: #Policy & {
		name: "vitess-partition-safety"
		rules: (#Clusters & {operations: ["UPDATE"]}).out
		variables: [
			{name: "keyspaces", expression: "has(object.spec.keyspaces) ? object.spec.keyspaces : []"},
			{name: "old", expression: "has(oldObject.spec.keyspaces) ? oldObject.spec.keyspaces : []"},
			// Keyspaces kept by the update that share no partitioning with their old spec.
			{name: "moved", expression: "variables.keyspaces.filter(k, variables.old.exists(o, o.name == k.name && has(o.partitionings) && size(o.partitionings) > 0 && !o.partitionings.exists(op, (has(k.partitionings) ? k.partitionings : []).exists(np, \(Same))))).map(k, k.name)"},
		]
		validations: [{
			expression:        "size(variables.moved) == 0"
			messageExpression: "\(Name) + ': keyspace ' + variables.moved[0] + ' would change its partitioning in place, which drops the data on its shards. Add the new partitioning beside the old one (reshardTo), move the data with the vreplication step, then drop the old one'"
		}]
	}

	// The Vitess major of each image whose tag starts with one, such as v24.0.6-mysql84.
	let Majors = {
		of:  string
		out: "['vtctld', 'vtgate', 'vttablet', 'vtbackup', 'vtorc'].filter(n, has(\(of).spec.images) && n in \(of).spec.images).map(n, \(of).spec.images[n].split('@')[0]).map(i, i.substring(i.lastIndexOf(':') + 1)).filter(t, t.matches('^v?[0-9]+[.]')).map(t, int(t.find('[0-9]+')))"
	}
	let Mysqld = {
		of:  string
		out: "has(\(of).spec.images) && has(\(of).spec.images.mysqld) && has(\(of).spec.images.mysqld.mysql80Compatible) ? \(of).spec.images.mysqld.mysql80Compatible : ''"
	}
	skew: #Policy & {
		name: "vitess-version-skew"
		rules: (#Clusters & {operations: ["CREATE", "UPDATE"]}).out
		variables: [
			{name: "majors", expression: (Majors & {of: "object"}).out},
			{name: "old", expression: "oldObject == null ? [] : \((Majors & {of: "oldObject"}).out)"},
			{name: "mysqld", expression: (Mysqld & {of: "object"}).out},
			{name: "oldMysqld", expression: "oldObject == null ? '' : \((Mysqld & {of: "oldObject"}).out)"},
			{name: "prepared", expression: "oldObject != null && has(oldObject.metadata.annotations) && '\(_preparedAnnotation)' in oldObject.metadata.annotations && oldObject.metadata.annotations['\(_preparedAnnotation)'] == 'true'"},
		]
		validations: [
			if vitess > 0 {
				expression:        "variables.majors.all(m, m == \(vitess) || m == \(vitess-1))"
				messageExpression: "\(Name) + ' asks for Vitess ' + string(variables.majors.filter(m, m != \(vitess) && m != \(vitess-1))[0]) + ', but the vitess addon runs an operator for Vitess \(vitess) and \(vitess-1) only'"
			},
			{
				expression:        "variables.majors.all(m, variables.old.all(o, m >= o && m <= o + 1))"
				messageExpression: "\(Name) + ' would move Vitess from ' + string(variables.old.max()) + ' to ' + string(variables.majors.filter(m, !variables.old.all(o, m >= o && m <= o + 1))[0]) + ': Vitess moves up one major at a time, and never back'"
			},
			{
				expression:        "!(variables.oldMysqld.contains('-mysql80') && variables.mysqld != '' && !variables.mysqld.contains('-mysql80')) || variables.prepared"
				messageExpression: "\(Name) + ' would move MySQL from 8.0 to 8.4 before it is prepared: set prepareMySQL84 on its cluster component and apply that on its own, wait for every tablet to restart, then set mysql to 8.4'"
			},
			{
				expression:        "!(variables.oldMysqld != '' && !variables.oldMysqld.contains('-mysql80') && variables.mysqld.contains('-mysql80'))"
				messageExpression: "\(Name) + ' would move MySQL from 8.4 back to 8.0, which MySQL does not support: 8.0 cannot read the data 8.4 wrote'"
			},
		]
	}

	out: [for o in deletion.objects {o}, for o in partition.objects {o}, for o in skew.objects {o}]
}

// #InUse refuses deleting the marker ConfigMap while a VitessCluster or an EtcdLockserver exists in any of namespaces:
// a policy per kind, with each object of that kind as a parameter, so it fails once per object found and passes when
// there are none. A binding reads one namespace, so there is one per namespace and kind.
#InUse: {
	marker:    string
	namespace: string
	namespaces: [...string]
	let Why = "the vitess addon runs the operator that manages it. Delete the Vitess clusters first, then disable again"
	let Kinds = [{kind: "VitessCluster", plural: "vitessclusters"}, {kind: "EtcdLockserver", plural: "etcdlockservers"}]
	out: [
		for k in Kinds {
			apiVersion: "admissionregistration.k8s.io/v1"
			kind:       "ValidatingAdmissionPolicy"
			metadata: name: "\(marker)-\(k.plural)"
			spec: {
				failurePolicy: "Fail"
				paramKind: {apiVersion: "planetscale.com/v2", kind: k.kind}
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
