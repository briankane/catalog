import "vela/test"

_check: {
	definition: "../definitions/vela-workflow-check"
	context: namespace: "vela-system"
	parameter: {policies: ["deploy-vela-workflow"], release: *"vela-workflow" | string}
}

// The hub alone.
_local: mocks: "vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out

_placed: {
	_clusters: [...string]
	out: [{$params: policies: ["deploy-vela-workflow"], $returns: placements: [for c in _clusters {cluster: c, namespace: ""}]}]
}

_controller: {
	_name:      string
	_namespace: string
	_instance:  string
	out: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {
			name:      _name
			namespace: _namespace
			labels: {
				"app.kubernetes.io/name":     "vela-workflow"
				"app.kubernetes.io/instance": _instance
			}
		}
		spec: {
			selector: matchLabels: {"app.kubernetes.io/name": "vela-workflow", "app.kubernetes.io/instance": _instance}
			template: {
				metadata: labels: {"app.kubernetes.io/name": "vela-workflow", "app.kubernetes.io/instance": _instance}
				spec: containers: [{name: _instance, image: "oamdev/vela-workflow:v0.8.0"}]
			}
		}
	}
}
_ns: {
	_name: string
	out: {apiVersion: "v1", kind: "Namespace", metadata: name: _name}
}

"nothing there yet, so the install goes ahead": test.#WorkflowStepExec & _check & _local & {
	expect: {phase: "succeeded", message: "No other vela-workflow controller on local"}
}

"the addon's own release, or 0.7.3's controller of the same name, is no obstacle": test.#WorkflowStepExec & _check & _local & {
	resources: [(_controller & {_name: "vela-workflow", _namespace: "vela-system", _instance: "vela-workflow"}).out]
	expect: phase: "succeeded"
}

"refuses another Helm release in vela-system, naming releaseName to take it over": test.#WorkflowStepExec & _check & _local & {
	resources: [(_controller & {_name: "workflow-vela-workflow", _namespace: "vela-system", _instance: "workflow"}).out]
	expect: {
		phase:   "failed"
		message: =~"^vela-workflow already runs on local: Deployment vela-system/workflow-vela-workflow, from Helm release vela-system/workflow\\. A second controller would run every WorkflowRun twice\\. Set releaseName=workflow to take that release over, or remove it first \\(runs and the CRDs stay\\)$"
	}
}

"refuses a release in another namespace, which can only be removed: the controller lives in vela-system": test.#WorkflowStepExec & _check & _local & {
	resources: [(_ns & {_name: "ops"}).out, (_controller & {_name: "vela-workflow", _namespace: "ops", _instance: "vela-workflow"}).out]
	expect: {
		phase:   "failed"
		message: =~"^vela-workflow already runs on local: Deployment ops/vela-workflow, from Helm release ops/vela-workflow\\. A second controller would run every WorkflowRun twice\\. Remove it first \\(runs and the CRDs stay\\): this addon runs the controller in vela-system, where it reads its step definitions$"
	}
}

"with releaseName set, that release is the addon's own": test.#WorkflowStepExec & _check & _local & {
	parameter: release: "workflow"
	resources: [(_controller & {_name: "workflow-vela-workflow", _namespace: "vela-system", _instance: "workflow"}).out]
	expect: phase: "succeeded"
}

"checks every cluster the controller goes to, naming the one that runs another": test.#WorkflowStepExec & _check & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "spoke", "spoke"]}).out
		"vela/kube": "#List": [
			{$params: cluster: "", $returns: values: items: []},
			{$params: cluster: "spoke", $returns: values: items: [(_controller & {_name: "workflow-vela-workflow", _namespace: "vela-system", _instance: "workflow"}).out]},
		]
	}
	expect: {phase: "failed", message: =~"^vela-workflow already runs on spoke: Deployment vela-system/workflow-vela-workflow"}
}

"fails on a cluster it can't read": test.#WorkflowStepExec & _check & _local & {
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: err: "connection refused"}]
	expect: {phase: "failed", message: "can't list Deployments on local: connection refused"}
}
