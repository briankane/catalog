import "vela/test"

_source: {
	definition: "ocm/v1alpha1/placement-decision"
	crds: ["crds/placementdecisions.yaml"]
	context: {name: "shop", namespace: "shop"}
}

_dec: {
	_name: *"edge-decision-1" | string
	_placement: *"edge" | string
	_ns: *"shop" | string
	_clusters: [...string]
	out: {
		apiVersion: "cluster.open-cluster-management.io/v1beta1"
		kind:       "PlacementDecision"
		metadata: {name: _name, namespace: _ns, labels: "cluster.open-cluster-management.io/placement": _placement}
		status: decisions: [for c in _clusters {clusterName: c, reason: ""}]
	}
}

"the clusters a Placement chose, sorted, across its decisions, each once": test.#SourceExec & _source & {
	parameter: placement: "edge"
	resources: [
		(_dec & {_clusters: ["us-1", "eu-1"]}).out,
		(_dec & {_name: "edge-decision-2", _clusters: ["ap-1", "eu-1"]}).out,
		// Another Placement's, and the same name in another namespace: neither is read.
		(_dec & {_name: "other-decision-1", _placement: "other", _clusters: ["dev-1"]}).out,
	]
	expect: {
		output: {placement: "edge", clusters: ["ap-1", "eu-1", "us-1"], count: 3} @exact()
		calls: "vela/kube": "#List": [{$params: {
			resource: {apiVersion: "cluster.open-cluster-management.io/v1beta1", kind: "PlacementDecision"}
			filter: {namespace: "shop", matchingLabels: {"cluster.open-cluster-management.io/placement": "edge"} @exact()}
		}}]
	}
}

"never another namespace's Placement, whatever it's given": test.#SourceExec & _source & {
	parameter: {placement: "edge", namespace: "platform"}
	resources: [(_dec & {_ns: "platform", _clusters: ["eu-1"]}).out, (_dec & {_clusters: ["us-1"]}).out]
	expect: {
		output: clusters: ["us-1"]
		calls: "vela/kube": "#List": [{$params: filter: namespace: "shop"}]
	}
}

"no clusters before OCM decides": test.#SourceExec & _source & {
	parameter: placement: "edge"
	expect: output: {placement: "edge", clusters: [], count: 0} @exact()
}
