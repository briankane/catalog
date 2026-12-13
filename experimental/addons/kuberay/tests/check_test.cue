import "vela/test"

_check: {
	definition: "../definitions/kuberay-check"
	context: namespace: "vela-system"
	parameter: {policies: ["deploy-kuberay"], namespace: *"ray-system" | string, release: *"kuberay-operator" | string}
}

// The hub alone.
_local: mocks: "vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out

_placed: {
	_clusters: [...string]
	out: [{$params: policies: ["deploy-kuberay"], $returns: placements: [for c in _clusters {cluster: c, namespace: ""}]}]
}

// An operator Deployment as the chart labels it (_instance set) or as upstream's kustomize does (none).
_operator: {
	_namespace: string
	_instance:  *"" | string
	out: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {
			name:      "kuberay-operator"
			namespace: _namespace
			labels: {
				"app.kubernetes.io/component": "kuberay-operator"
				if _instance != "" {
					"app.kubernetes.io/name":       "kuberay-operator"
					"app.kubernetes.io/instance":   _instance
					"app.kubernetes.io/managed-by": "Helm"
				}
				if _instance == "" {"app.kubernetes.io/name": "kuberay"}
			}
		}
		spec: {
			selector: matchLabels: "app.kubernetes.io/component": "kuberay-operator"
			template: {
				metadata: labels: "app.kubernetes.io/component": "kuberay-operator"
				spec: containers: [{name: "kuberay-operator", image: "quay.io/kuberay/operator:v1.8.0"}]
			}
		}
	}
}
_ns: {
	_name: string
	out: {apiVersion: "v1", kind: "Namespace", metadata: name: _name}
}

"nothing there yet, so the install goes ahead": test.#WorkflowStepExec & _check & _local & {
	expect: {phase: "succeeded", message: "No other KubeRay operator on local"}
}

"refuses the operator from upstream's helm install in default, naming the way to take it over": test.#WorkflowStepExec & _check & _local & {
	resources: [(_operator & {_namespace: "default", _instance: "kuberay-operator"}).out]
	expect: {
		phase:   "failed"
		message: =~"^KubeRay already runs on local: Deployment default/kuberay-operator, from Helm release default/kuberay-operator\\. Two operators would reconcile every RayCluster twice\\. Remove it first \\(RayClusters, RayJobs, RayServices and the CRDs stay\\), set namespace=default to take that release over in place, or set chartInstall=false to keep it and install the definitions alone$"
	}
}

"refuses the operator from upstream's kustomize, which no release can take over": test.#WorkflowStepExec & _check & _local & {
	resources: [(_ns & {_name: "ray-system"}).out, (_operator & {_namespace: "ray-system"}).out]
	expect: {
		phase:   "failed"
		message: =~"^KubeRay already runs on local: Deployment ray-system/kuberay-operator, applied outside Helm\\. Two operators would reconcile every RayCluster twice\\. Remove it first \\(RayClusters, RayJobs, RayServices and the CRDs stay\\), or set chartInstall=false to keep it and install the definitions alone$"
	}
}

"the addon's own release is no obstacle": test.#WorkflowStepExec & _check & _local & {
	parameter: namespace: "ray"
	resources: [(_ns & {_name: "ray"}).out, (_operator & {_namespace: "ray", _instance: "kuberay-operator"}).out]
	expect: {phase: "succeeded", message: "No other KubeRay operator on local"}
}

"a release named with releaseName is the addon's own": test.#WorkflowStepExec & _check & _local & {
	parameter: {namespace: "default", release: "ray"}
	resources: [(_operator & {_namespace: "default", _instance: "ray"}).out]
	expect: phase: "succeeded"
}

"the same release name in another namespace is not the addon's": test.#WorkflowStepExec & _check & _local & {
	resources: [(_ns & {_name: "kuberay"}).out, (_operator & {_namespace: "kuberay", _instance: "kuberay-operator"}).out]
	expect: {phase: "failed", message: =~"Deployment kuberay/kuberay-operator, from Helm release kuberay/kuberay-operator\\..*set namespace=kuberay"}
}

"checks every cluster KubeRay goes to, naming the one that runs another": test.#WorkflowStepExec & _check & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "gpu", "gpu"]}).out
		"vela/kube": "#List": [
			{$params: cluster: "", $returns: values: items: []},
			{$params: cluster: "gpu", $returns: values: items: [(_operator & {_namespace: "default", _instance: "kuberay-operator"}).out]},
		]
	}
	expect: {phase: "failed", message: =~"^KubeRay already runs on gpu: Deployment default/kuberay-operator"}
}

"fails on a cluster it can't read": test.#WorkflowStepExec & _check & _local & {
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: err: "connection refused"}]
	expect: {phase: "failed", message: "can't list Deployments on local: connection refused"}
}
