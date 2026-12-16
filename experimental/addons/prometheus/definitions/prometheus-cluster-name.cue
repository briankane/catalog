// Writes the name of each cluster the topology places Prometheus on into a ConfigMap there, which Prometheus reads
// into its cluster external label. A step, as the one kind an addon's own Application can use from its definitions,
// and the placements name every cluster whether the topology lists them or selects them all.
import (
	"vela/kube"
	"vela/multicluster"
)

"prometheus-cluster-name": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Writes the name of each cluster the prometheus addon runs on into its prometheus-cluster ConfigMap, for the cluster label."
}
template: {
	parameter: {
		// +usage=Namespace Prometheus runs in
		namespace: string
		// +usage=The topology policies placing Prometheus
		policies: [...string]
	}

	_placements: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
	_clusters: [if _placements.$returns != _|_ for p in _placements.$returns.placements {p.cluster}]

	apply: {
		for c in _clusters {
			(c): kube.#Apply & {$params: {
				cluster: c
				value: {
					apiVersion: "v1"
					kind:       "ConfigMap"
					metadata: {name: "prometheus-cluster", namespace: parameter.namespace}
					data: name: c
				}
			}}
		}
	}
}
