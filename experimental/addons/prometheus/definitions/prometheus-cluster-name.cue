// Writes the name of the cluster it is deployed to into a ConfigMap, which Prometheus reads into its cluster external
// label. A component's context.cluster is its placement's, so one Application names every cluster without listing them.
"prometheus-cluster-name": {
	type: "component"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Writes the name of the cluster it runs on into the prometheus-cluster ConfigMap, for the prometheus addon's cluster label."
	attributes: workload: definition: {apiVersion: "v1", kind: "ConfigMap"}
}
template: {
	parameter: {
		// +usage=Namespace Prometheus runs in
		namespace: string
	}
	output: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: "prometheus-cluster", namespace: parameter.namespace}
		// KubeVela names the hub local.
		data: name: [if context.cluster != _|_ if context.cluster != "" {context.cluster}, "local"][0]
	}
}
