import "vela/test"

_placement: {
	definition: "ocm/v1alpha1/placement"
	context: {name: "edge", namespace: "shop"}
}

// _p is the Placement the component renders, as OCM's placement controller reports it.
_p: {
	_satisfied: *"True" | string
	_reason:    *"AllDecisionsScheduled" | string
	_selected:  *2 | int
	_spec: {...}
	out: {
		apiVersion: "cluster.open-cluster-management.io/v1beta1"
		kind:       "Placement"
		metadata: {name: "edge", namespace: "shop"}
		spec: _spec
		status: {
			numberOfSelectedClusters: _selected
			conditions: [{
				type:               "PlacementSatisfied"
				status:             _satisfied
				reason:             _reason
				message:            "All cluster decisions scheduled"
				lastTransitionTime: "2026-12-17T10:00:00Z"
			}, {
				type:               "PlacementMisconfigured"
				status:             "False"
				reason:             "Succeedconfigured"
				message:            "Placement configurations check pass"
				lastTransitionTime: "2026-12-17T10:00:00Z"
			}]
		}
	}
}

"every cluster in the sets bound to the namespace, when nothing narrows it": test.#ComponentRender & _placement & {
	parameter: {}
	expect: output: {
		apiVersion: "cluster.open-cluster-management.io/v1beta1"
		kind:       "Placement"
		metadata: {name: "edge", namespace: "shop"}
		spec: {} @exact()
	}
}

"cluster sets, a count, labels and claims": test.#ComponentRender & _placement & {
	parameter: {
		clusterSets: ["edge", "eu"]
		numberOfClusters: 2
		labels: {region: "eu", tier: "prod"}
		claims: {"platform.open-cluster-management.io": "k3s"}
	}
	expect: output: spec: {
		clusterSets: ["edge", "eu"]
		numberOfClusters: 2
		predicates: [{
			requiredClusterSelector: {
				labelSelector: {matchLabels: {region: "eu", tier: "prod"}} @exact()
				claimSelector: {matchExpressions: [{key: "platform.open-cluster-management.io", operator: "In", values: ["k3s"]}]} @exact()
			} @exact()
		}] @exact()
	} @exact()
}

"labels alone select without a claim selector": test.#ComponentRender & _placement & {
	parameter: labels: region: "eu"
	expect: output: spec: predicates: [{requiredClusterSelector: {labelSelector: matchLabels: region: "eu"} @exact()}]
}

"prioritizers rank the clusters, additively": test.#ComponentRender & _placement & {
	parameter: prioritizers: [{builtIn: "ResourceAllocatableMemory", weight: 3}, {builtIn: "Steady"}]
	expect: output: spec: prioritizerPolicy: {
		mode: "Additive"
		configurations: [
			{scoreCoordinate: {type: "BuiltIn", builtIn: "ResourceAllocatableMemory"}, weight: 3},
			{scoreCoordinate: {type: "BuiltIn", builtIn: "Steady"}, weight: 1},
		] @exact()
	} @exact()
}

"refuses a prioritizer OCM doesn't have": test.#ComponentRender & _placement & {
	parameter: prioritizers: [{builtIn: "Cheapest"}]
	expect: error: =~"Cheapest"
}

"refuses a weight outside -10 to 10": test.#ComponentRender & _placement & {
	parameter: prioritizers: [{builtIn: "Balance", weight: 11}]
	expect: error: =~"11"
}

"refuses no clusters at all": test.#ComponentRender & _placement & {
	parameter: numberOfClusters: 0
	expect: error: =~"numberOfClusters"
}

"tolerations let a tainted cluster be chosen": test.#ComponentRender & _placement & {
	parameter: tolerations: [{key: "cluster.open-cluster-management.io/unreachable", operator: "Exists"}, {key: "gpu", value: "a100", effect: "NoSelect"}]
	expect: output: spec: tolerations: [
		{key: "cluster.open-cluster-management.io/unreachable", operator: "Exists", value?: _|_, effect?: _|_},
		{key: "gpu", operator: "Equal", value: "a100", effect: "NoSelect"},
	] @exact()
}

"healthy once satisfied, with the count": test.#ComponentStatus & _placement & {
	parameter: numberOfClusters: 2
	observed: output: (_p & {_spec: numberOfClusters: 2}).out
	expect: {
		healthy: true
		message: "2 of 2 clusters selected"
		details: {selected: "2"} @exact()
	}
}

"every matching cluster when no count is asked": test.#ComponentStatus & _placement & {
	parameter: {}
	observed: output: (_p & {_selected: 3}).out
	expect: {
		healthy: true
		message: "3 clusters selected"
	}
}

"not healthy while too few clusters match, naming OCM's reason": test.#ComponentStatus & _placement & {
	parameter: numberOfClusters: 3
	observed: output: (_p & {_satisfied: "False", _reason: "NotAllDecisionsScheduled", _spec: numberOfClusters: 3}).out
	expect: {
		healthy: false
		message: "2 of 3 clusters selected: NotAllDecisionsScheduled"
	}
}

"not healthy before OCM has decided": test.#ComponentStatus & _placement & {
	parameter: {}
	observed: output: {
		apiVersion: "cluster.open-cluster-management.io/v1beta1"
		kind:       "Placement"
		metadata: {name: "edge", namespace: "shop"}
		spec: {}
	}
	expect: {
		healthy: false
		message: "Waiting for OCM to place it"
	}
}
