"service-account": {
	type:        "component"
	alias:       "Spark Service Account"
	description: "The service account Spark drivers and Connect servers run as in a namespace, with the Role the driver needs to run its executors there: what every namespace that runs Spark needs."
	attributes: {
		workload: {
			definition: {apiVersion: "v1", kind: "ServiceAccount"}
			type: "serviceaccounts"
		}
		status: {
			healthPolicy: "isHealth: true"
			customStatus: #"""
				message: "Spark drivers here can run as \(context.output.metadata.name)"
				"""#
			details: #"""
				serviceAccount: context.output.metadata.name
				"""#
		}
	}
}

template: {
	// The chart's own driver Role: the driver makes its executors, their ConfigMaps, volume claims and services, in its
	// own namespace. Nothing cluster-wide, and nothing else: a job that needs more gets it from the platform's RBAC.
	_role: "\(parameter.name)-driver"

	output: {
		apiVersion: "v1"
		kind:       "ServiceAccount"
		metadata: name: parameter.name
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for s in parameter.imagePullSecrets {name: s}]}
	}
	outputs: {
		role: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: name: _role
			rules: [{
				apiGroups: [""]
				resources: ["pods", "configmaps", "persistentvolumeclaims", "services"]
				verbs: ["get", "list", "watch", "create", "update", "patch", "delete", "deletecollection"]
			}]
		}
		binding: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: name: _role
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: _role}
			subjects: [{kind: "ServiceAccount", name: parameter.name, namespace: context.namespace}]
		}
	}

	parameter: {
		// +usage=The service account's name, which an application's driver.serviceAccount names. Default: spark, the application component's default
		// +ui:label=Name
		name: *"spark" | =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Secrets in the namespace holding the credentials to pull the Spark images
		// +ui:advanced
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
	}
}
