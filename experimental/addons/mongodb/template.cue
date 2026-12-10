package main

_install: {
	name: "mongodb"
	// Fixed, so the addons that run MongoDB replica sets can let the operator reach them past their network policies.
	namespace: "mongodb"
	chart: {
		source:     "mongodb-kubernetes"
		repoURL:    "oci://quay.io/mongodb/helm-charts"
		version:    parameter.version
		minVersion: "1.17.0"
	}
	values: operator: {
		// Every namespace: each replica set brings its own ServiceAccount, so the chart makes none elsewhere.
		watchNamespace: *"*" | _
		// MongoDBCommunity alone: the other kinds need MongoDB Enterprise and Ops Manager.
		watchedResources: *["mongodbcommunity"] | _
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}]
	}
}
