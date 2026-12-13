import "vela/test"

_check: {
	definition: "../definitions/spark-operator-check"
	context: namespace: "vela-system"
	parameter: {policies: ["deploy-spark-operator"], namespace: *"spark-operator" | string, release: *"spark-operator" | string}
}

// The hub alone.
_local: mocks: "vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out

_placed: {
	_clusters: [...string]
	out: [{$params: policies: ["deploy-spark-operator"], $returns: placements: [for c in _clusters {cluster: c, namespace: ""}]}]
}

// A Deployment labelled as either chart labels its controller.
_operator: {
	_name:      string
	_namespace: string
	_instance:  string
	_image:     *"ghcr.io/kubeflow/spark-operator/controller:2.6.1" | string
	_labels: {...}
	out: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {
			name:      _name
			namespace: _namespace
			labels: {
				"app.kubernetes.io/name":       "spark-operator"
				"app.kubernetes.io/instance":   _instance
				"app.kubernetes.io/managed-by": "Helm"
			} & _labels
		}
		spec: {
			selector: matchLabels: "app.kubernetes.io/name": "spark-operator"
			template: {
				metadata: labels: "app.kubernetes.io/name": "spark-operator"
				spec: containers: [{name: "spark-operator", image: _image}]
			}
		}
	}
}
_ns: {
	_name: string
	out: {apiVersion: "v1", kind: "Namespace", metadata: name: _name}
}

"nothing there yet, so the install goes ahead": test.#WorkflowStepExec & _check & _local & {
	expect: {phase: "succeeded", message: "No other Spark operator on local"}
}

"refuses the old spark-kubernetes-operator addon's operator, naming the addon to disable": test.#WorkflowStepExec & _check & _local & {
	resources: [(_ns & {_name: "spark-operator"}).out, (_operator & {
		_name:      "spark-operator-spark-operator-helm"
		_namespace: "spark-operator"
		_instance:  "spark-operator-spark-operator-helm"
		_image:     "ghcr.io/googlecloudplatform/spark-operator:v1beta2-1.3.8-3.1.1"
		_labels: {"helm.toolkit.fluxcd.io/name": "spark-operator-helm", "helm.toolkit.fluxcd.io/namespace": "spark-operator"}
	}).out]
	expect: {
		phase:   "failed"
		message: "The spark-kubernetes-operator addon's Spark operator runs on local: Deployment spark-operator/spark-operator-spark-operator-helm. Two operators would submit every SparkApplication twice. Disable spark-kubernetes-operator first (vela addon disable spark-kubernetes-operator; the CRDs and SparkApplications outside its spark-cluster namespace stay), then enable this addon"
	}
}

"names the old addon by its image too, where Flux's labels are gone": test.#WorkflowStepExec & _check & _local & {
	resources: [(_ns & {_name: "spark"}).out, (_operator & {
		_name:      "spark-operator"
		_namespace: "spark"
		_instance:  "spark-operator"
		_image:     "ghcr.io/googlecloudplatform/spark-operator:v1beta2-1.3.8-3.1.1"
	}).out]
	expect: {phase: "failed", message: =~"^The spark-kubernetes-operator addon's Spark operator runs on local: Deployment spark/spark-operator\\."}
}

"refuses another release of the Kubeflow chart, with the way out": test.#WorkflowStepExec & _check & _local & {
	resources: [(_ns & {_name: "data"}).out, (_operator & {_name: "spark-controller", _namespace: "data", _instance: "spark"}).out]
	expect: {
		phase:   "failed"
		message: "A Spark operator already runs on local: Deployment data/spark-controller, from Helm release data/spark. Two operators would submit every SparkApplication twice. Remove it first (SparkApplications and the CRDs stay), or set chartInstall=false to keep it and install the definitions alone"
	}
}

"the addon's own release is no obstacle": test.#WorkflowStepExec & _check & _local & {
	resources: [(_ns & {_name: "spark-operator"}).out,
		(_operator & {_name: "spark-operator-controller", _namespace: "spark-operator", _instance: "spark-operator"}).out,
		(_operator & {_name: "spark-operator-webhook", _namespace: "spark-operator", _instance: "spark-operator"}).out,
	]
	expect: phase: "succeeded"
}

"a release taken over by name is the addon's own": test.#WorkflowStepExec & _check & _local & {
	parameter: release: "spark"
	resources: [(_ns & {_name: "spark-operator"}).out, (_operator & {_name: "spark-controller", _namespace: "spark-operator", _instance: "spark"}).out]
	expect: phase: "succeeded"
}

"the same release name in another namespace is not the addon's": test.#WorkflowStepExec & _check & _local & {
	resources: [(_ns & {_name: "other"}).out, (_operator & {_name: "spark-operator-controller", _namespace: "other", _instance: "spark-operator"}).out]
	expect: {phase: "failed", message: =~"Deployment other/spark-operator-controller, from Helm release other/spark-operator\\."}
}

"checks every cluster the operator goes to, naming the one that runs another": test.#WorkflowStepExec & _check & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "batch", "batch"]}).out
		"vela/kube": "#List": [
			{$params: cluster: "", $returns: values: items: []},
			{$params: cluster: "batch", $returns: values: items: [(_operator & {_name: "spark-controller", _namespace: "data", _instance: "spark"}).out]},
		]
	}
	expect: {
		phase:   "failed"
		message: =~"^A Spark operator already runs on batch: Deployment data/spark-controller"
		calls: "vela/kube": "#List": [{$params: {cluster: "", filter: matchingLabels: "app.kubernetes.io/name": "spark-operator"}}, {$params: cluster: "batch"}] @exact()
	}
}

"fails on a cluster it can't read": test.#WorkflowStepExec & _check & _local & {
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: err: "connection refused"}]
	expect: {phase: "failed", message: "can't list Deployments on local: connection refused"}
}

// The placements arrive after a first pass that has none, which mustn't read as no clusters at all.
"waits while the placements can't be read yet": test.#WorkflowStepExec & _check & {
	mocks: "vela/multicluster": "#GetPlacementsFromTopologyPolicies": [{$params: policies: ["deploy-spark-operator"], $returns: err: "not ready"}]
	expect: {phase: "running", message: "Waiting for the clusters the Spark operator goes to"}
}
