// This file sorts first: vela def test's render cases leak the kinds they output into client-go's global scheme.
import "vela/test"

_deploy: {
	definition: "ocm/v1alpha1/deploy"
	context: {appName: "shop", namespace: "shop"}
	parameter: {placement: *"edge" | string, components: *["web"] | [...string]}
}

_placementObj: {
	_satisfied: *"True" | string
	_reason:    *"AllDecisionsScheduled" | string
	_misconfigured: *"False" | string
	_conds: *true | bool
	out: {
		apiVersion: "cluster.open-cluster-management.io/v1beta1"
		kind:       "Placement"
		metadata: {name: "edge", namespace: "shop"}
		spec: numberOfClusters: 2
		if _conds {
			status: conditions: [
				{type: "PlacementSatisfied", status: _satisfied, reason: _reason, message: "m"},
				{type: "PlacementMisconfigured", status: _misconfigured, reason: "r", message: "invalid predicate"},
			]
		}
	}
}

_decision: {
	_name: *"edge-decision-1" | string
	_clusters: [...string]
	out: {
		apiVersion: "cluster.open-cluster-management.io/v1beta1"
		kind:       "PlacementDecision"
		metadata: {name: _name, namespace: "shop", labels: "cluster.open-cluster-management.io/placement": "edge"}
		status: decisions: [for c in _clusters {clusterName: c, reason: ""}]
	}
}

// _gw is KubeVela's answer for each cluster the step checks: registered, or not.
_gw: {
	_registered: [...string]
	_missing: *[] | [...string]
	out: [
		for c in _registered {$params: value: {kind: "ClusterGateway", metadata: name: c}, $returns: value: {apiVersion: "cluster.core.oam.dev/v1alpha1", kind: "ClusterGateway", metadata: name: c}},
		for c in _missing {$params: value: {kind: "ClusterGateway", metadata: name: c}, $returns: err: "clustergateways.cluster.core.oam.dev \"\(c)\" not found"},
	]
}

_mocks: {
	_placement: {...}
	_decisions: [...{...}]
	_registered: *["eu-1", "us-1"] | [...string]
	_missing: *[] | [...string]
	let Reg = _registered
	let Miss = _missing
	out: "vela/multicluster": "#Deploy": [{$returns: {}}]
	out: "vela/kube": {
		"#Read": [{$params: value: {kind: "Placement", metadata: {name: "edge", namespace: "shop"}}, $returns: value: _placement}, for g in (_gw & {_registered: Reg, _missing: Miss}).out {g}]
		"#List": [{$params: {resource: kind: "PlacementDecision", filter: {namespace: "shop", matchingLabels: "cluster.open-cluster-management.io/placement": "edge"}}, $returns: values: items: _decisions}]
	}
}

"deploys the named components to the clusters OCM chose, with the Application's override policies": test.#WorkflowStepExec & _deploy & {
	parameter: policies: ["small"]
	mocks: (_mocks & {
		_placement: (_placementObj).out
		_decisions: [(_decision & {_clusters: ["us-1", "eu-1"]}).out, (_decision & {_name: "edge-decision-2", _clusters: ["eu-1"]}).out]
	}).out
	expect: {
		phase:   "succeeded"
		message: "Deployed web to eu-1, us-1, chosen by Placement edge"
		calls: "vela/multicluster": "#Deploy": [{$params: {
			policies: ["small"]
			parallelism:              5
			ignoreTerraformComponent: true
			inlinePolicies: [
				{name: "ocm-edge-components", type: "override", properties: {selector: ["web"]} @exact()},
				{name: "ocm-edge-clusters", type: "topology", properties: {clusters: ["eu-1", "us-1"]} @exact()},
			] @exact()
		}}]
	}
}

"namespace places them in another namespace on each cluster": test.#WorkflowStepExec & _deploy & {
	parameter: namespace: "shop-prod"
	mocks: (_mocks & {_placement: (_placementObj).out, _decisions: [(_decision & {_clusters: ["eu-1"]}).out]}).out
	expect: calls: "vela/multicluster": "#Deploy": [{$params: inlinePolicies: [_, {properties: {clusters: ["eu-1"], namespace: "shop-prod"} @exact()}]}]
}

"waits while OCM is still choosing": test.#WorkflowStepExec & _deploy & {
	mocks: (_mocks & {_placement: (_placementObj & {_conds: false}).out, _decisions: []}).out
	expect: {
		phase:   "running"
		message: "Waiting for Placement edge to choose clusters"
		calls: "vela/multicluster"?: _|_
	}
}

"waits while fewer clusters than asked match, with OCM's reason": test.#WorkflowStepExec & _deploy & {
	mocks: (_mocks & {_placement: (_placementObj & {_satisfied: "False", _reason: "NotAllDecisionsScheduled"}).out, _decisions: [(_decision & {_clusters: ["eu-1"]}).out]}).out
	expect: {
		phase:   "running"
		message: "Waiting for Placement edge: NotAllDecisionsScheduled (1 cluster chosen so far)"
		calls: "vela/multicluster"?: _|_
	}
}

"waits for a Placement that isn't there yet": test.#WorkflowStepExec & _deploy & {
	mocks: "vela/kube": {
		"#Read": [{$params: value: kind: "Placement", $returns: err: "placements.cluster.open-cluster-management.io \"edge\" not found"}]
		"#List": [{$params: resource: kind: "PlacementDecision", $returns: values: items: []}]
	}
	expect: {
		phase:   "running"
		message: "Waiting for Placement edge: placements.cluster.open-cluster-management.io \"edge\" not found"
	}
}

"fails on a misconfigured Placement": test.#WorkflowStepExec & _deploy & {
	mocks: (_mocks & {_placement: (_placementObj & {_misconfigured: "True", _satisfied: "False"}).out, _decisions: []}).out
	expect: {phase: "failed", message: "Placement edge is misconfigured: invalid predicate"}
}

"refuses a decision with no clusters": test.#WorkflowStepExec & _deploy & {
	mocks: (_mocks & {_placement: (_placementObj & {_satisfied: "False", _reason: "NoManagedClusterMatched"}).out, _decisions: []}).out
	expect: {phase: "failed", message: "Placement edge chose no clusters (NoManagedClusterMatched): set allowEmpty to deploy nowhere"}
}

"allowEmpty deploys nowhere when no clusters match": test.#WorkflowStepExec & _deploy & {
	parameter: allowEmpty: true
	mocks: (_mocks & {_placement: (_placementObj & {_satisfied: "False", _reason: "NoManagedClusterMatched"}).out, _decisions: []}).out
	expect: {
		phase:   "succeeded"
		message: "Placement edge chose no clusters: nothing deployed"
		calls: "vela/multicluster"?: _|_
	}
}

"refuses a chosen cluster KubeVela can't reach, naming it": test.#WorkflowStepExec & _deploy & {
	mocks: (_mocks & {
		_placement: (_placementObj).out
		_decisions: [(_decision & {_clusters: ["eu-1", "us-1"]}).out]
		_registered: ["eu-1"]
		_missing: ["us-1"]
	}).out
	expect: {
		phase:   "failed"
		message: "Placement edge chose us-1, which isn't registered with KubeVela: is it in the ocm addon's bridge Placement?"
		calls: "vela/multicluster"?: _|_
	}
}

"refuses deploying the Placement itself to the clusters": test.#WorkflowStepExec & _deploy & {
	parameter: components: ["edge", "web"]
	mocks: (_mocks & {_placement: (_placementObj).out, _decisions: [(_decision & {_clusters: ["eu-1"]}).out]}).out
	expect: {phase: "failed", message: =~"components can't include the placement edge"}
}

"refuses no components": test.#WorkflowStepExec & _deploy & {
	parameter: components: []
	mocks: (_mocks & {_placement: (_placementObj).out, _decisions: []}).out
	expect: {phase: "failed", message: =~"components names none"}
}
