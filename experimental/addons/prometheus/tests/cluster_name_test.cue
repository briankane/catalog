import "vela/test"

_clusterName: {
	definition: "../definitions/prometheus-cluster-name"
	context: appName: "addon-prometheus"
	parameter: {namespace: "monitoring", policies: ["deploy-prometheus"]}
}

_cm: {
	_c: string
	$params: {
		cluster: _c
		value: {
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {name: "prometheus-cluster", namespace: "monitoring"}
			data: {name: _c} @exact()
		}
	}
}

"writes each cluster's own name on that cluster, the hub as local": test.#WorkflowStepExec & _clusterName & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": {
			$params: policies: ["deploy-prometheus"]
			$returns: placements: [{cluster: "local", namespace: ""}, {cluster: "eu-west", namespace: ""}]
		}
		"vela/kube": "#Apply": [{$returns: value: {}}]
	}
	expect: {
		phase: "succeeded"
		calls: "vela/kube": "#Apply": [_cm & {_c: "local"}, _cm & {_c: "eu-west"}] @exact()
	}
}
