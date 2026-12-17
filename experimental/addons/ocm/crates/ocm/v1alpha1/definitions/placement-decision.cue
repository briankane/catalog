import (
	"list"
	"vela/kube"
)

"placement-decision": {
	type:        "source"
	alias:       "OCM Placement Decision"
	description: "The clusters an Open Cluster Management Placement chose, sorted: for a component's properties, or a step's forEach over the clusters. Read when the workflow runs and again at most every 30 seconds; a step that used it isn't run again when it changes."
}

template: {
	schema: {
		placement: string
		clusters: [...string]
		count: int
	}

	storage: {
		storageTTL:     "30s"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The Placement: an ocm/v1alpha1/placement component's name, or any Placement's
		// +ui:label=Placement
		placement: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Its namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_list: kube.#List & {$params: {
		resource: {apiVersion: "cluster.open-cluster-management.io/v1beta1", kind: "PlacementDecision"}
		filter: {
			namespace: *parameter.namespace | context.namespace
			matchingLabels: "cluster.open-cluster-management.io/placement": parameter.placement
		}
	}}
	// OCM splits a large decision over several PlacementDecisions.
	_names: {for d in *_list.$returns.items | [] for x in *d.status.decisions | [] {(x.clusterName): true}}

	output: {
		placement: parameter.placement
		clusters: list.SortStrings([for n, _ in _names {n}])
		count: len(clusters)
	}
}
