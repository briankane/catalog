import "vela/test"

_clusterName: {
	definition: "../definitions/prometheus-cluster-name"
	parameter: namespace: "monitoring"
}

"writes the name of the cluster it is deployed to": test.#ComponentRender & _clusterName & {
	context: {name: "prometheus-cluster-name", namespace: "vela-system", appName: "addon-prometheus", cluster: "eu-west"}
	expect: output: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: "prometheus-cluster", namespace: "monitoring"}
		data: {name: "eu-west"} @exact()
	}
}

"the hub is local": test.#ComponentRender & _clusterName & {
	context: {name: "prometheus-cluster-name", namespace: "vela-system", appName: "addon-prometheus", cluster: "local"}
	expect: output: data: name: "local"
}

"a render with no cluster is the hub's": test.#ComponentRender & _clusterName & {
	context: {name: "prometheus-cluster-name", namespace: "vela-system", appName: "addon-prometheus"}
	expect: output: data: name: "local"
}
