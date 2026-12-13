import "vela/test"

_sa: {
	definition: "spark/v1alpha1/service-account"
	context: {name: "spark", namespace: "batch"}
}

// The chart's own driver Role, rule for rule: what spark-submit's driver needs to run its executors.
_driverRules: [{
	apiGroups: [""]
	resources: ["pods", "configmaps", "persistentvolumeclaims", "services"]
	verbs: ["get", "list", "watch", "create", "update", "patch", "delete", "deletecollection"]
}]

"a spark service account, with the driver's Role in this namespace and nothing else": test.#ComponentRender & _sa & {
	expect: {
		output: {
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: name: "spark"
		} @exact()
		outputs: {
			role: {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: name: "spark-driver"
				rules: _driverRules @exact()
			} @exact()
			binding: {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: name: "spark-driver"
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "spark-driver"} @exact()
				subjects: [{kind: "ServiceAccount", name: "spark", namespace: "batch"}] @exact()
			} @exact()
		} @exact()
	}
}

"another name, and pull secrets for private images": test.#ComponentRender & _sa & {
	parameter: {name: "etl", imagePullSecrets: ["registry"]}
	expect: {
		output: {metadata: name: "etl", imagePullSecrets: [{name: "registry"}] @exact()}
		outputs: {
			role: metadata: name: "etl-driver"
			binding: subjects: [{name: "etl"}]
		}
	}
}

"refuses a name that isn't a Kubernetes name": test.#ComponentRender & _sa & {
	parameter: name: "Spark Driver"
	expect: error:   =~"Spark Driver"
}

"healthy once applied, saying what runs as it": test.#ComponentStatus & _sa & {
	expect: {healthy: true, message: "Spark drivers here can run as spark", details: {serviceAccount: "spark"} @exact()}
}
