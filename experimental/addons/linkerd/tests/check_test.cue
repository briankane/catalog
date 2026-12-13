import "vela/test"

// The linkerd-check step, as the addon's workflow runs it ahead of the deploy, with the cluster's answers mocked.
_step: {
	definition: "../definitions/linkerd-check"
	parameter: policies: ["deploy-linkerd"]
}

_placed: {
	_clusters: [...string]
	out: [{$params: policies: ["deploy-linkerd"], $returns: placements: [for c in _clusters {cluster: c, namespace: ""}]}]
}

// Mocks match a call's $params as far as they go, and "" for the hub matches any cluster: list a spoke's first.

// The identity Deployment on _cluster ("" for the hub): absent, or with _meta as its metadata.
_identity: {
	_cluster: *"" | string
	_meta?: {...}
	out: {
		$params: {cluster: _cluster, value: {kind: "Deployment", metadata: {name: "linkerd-identity", namespace: "linkerd"}}}
		if _meta == _|_ {$returns: err: "deployments.apps \"linkerd-identity\" not found"}
		if _meta != _|_ {$returns: value: metadata: _meta & {name: "linkerd-identity", namespace: "linkerd"}}
	}
}

// cert-manager's Certificate CRD on _cluster: there unless _missing.
_certManager: {
	_cluster: *"" | string
	_missing: *false | bool
	out: {
		$params: {cluster: _cluster, value: {kind: "CustomResourceDefinition", metadata: name: "certificates.cert-manager.io"}}
		if _missing {$returns: err: "customresourcedefinitions.apiextensions.k8s.io \"certificates.cert-manager.io\" not found"}
		if !_missing {$returns: value: metadata: name: "certificates.cert-manager.io"}
	}
}

_helm: {
	_release: *"linkerd-control-plane" | string
	_ns:      *"linkerd" | string
	out: annotations: {
		"meta.helm.sh/release-name":      _release
		"meta.helm.sh/release-namespace": _ns
		"linkerd.io/created-by":          "linkerd/helm edge-26.12.3"
	}
}

"passes a cluster with no Linkerd yet": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#Read": [(_identity & {}).out, (_certManager & {}).out]
	}
	expect: {phase: "succeeded", message: "Nothing in Linkerd's way on local"}
}

"passes a control plane in Linkerd's own Helm release, which the install takes over": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#Read": [(_identity & {_meta: (_helm & {}).out}).out, (_certManager & {}).out]
	}
	expect: {phase: "succeeded", message: "Nothing in Linkerd's way on local"}
}

"refuses a control plane the CLI installed, naming chartInstall": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#Read": [(_identity & {_meta: annotations: "linkerd.io/created-by": "linkerd/cli edge-26.12.3"}).out, (_certManager & {}).out]
	}
	expect: {
		phase:   "failed"
		message: "cluster local already runs Linkerd, installed by the linkerd CLI (linkerd/cli edge-26.12.3), which the addon can't take over: use it with chartInstall=false, which installs the definitions alone, or remove it with linkerd uninstall first"
	}
}

"refuses Buoyant Enterprise for Linkerd": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#Read": [(_identity & {_meta: annotations: {"linkerd.io/created-by": "linkerd/helm enterprise-2.20.0", "meta.helm.sh/release-name": "linkerd-control-plane", "meta.helm.sh/release-namespace": "linkerd"}}).out, (_certManager & {}).out]
	}
	expect: {
		phase:   "failed"
		message: =~"^cluster local already runs Buoyant Enterprise for Linkerd \\(linkerd/helm enterprise-2\\.20\\.0\\), which the addon doesn't install: use it with chartInstall=false"
	}
}

"refuses a Helm release of another name": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#Read": [(_identity & {_meta: (_helm & {_release: "linkerd"}).out}).out, (_certManager & {}).out]
	}
	expect: {
		phase:   "failed"
		message: "cluster local already runs Linkerd from Helm release linkerd/linkerd, and the addon installs it as linkerd/linkerd-control-plane: use it with chartInstall=false, which installs the definitions alone, or remove it first"
	}
}

"refuses one applied by hand": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#Read": [(_identity & {_meta: labels: app: "x"}).out, (_certManager & {}).out]
	}
	expect: {phase: "failed", message: =~"^cluster local already runs Linkerd, applied by hand"}
}

"waits for cert-manager's CRDs, naming the cluster": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "eu-1"]}).out
		"vela/kube": "#Read": [(_identity & {_cluster: "eu-1"}).out, (_certManager & {_cluster: "eu-1", _missing: true}).out, (_identity & {}).out, (_certManager & {}).out]
	}
	expect: {phase: "running", message: "waiting for cert-manager's CRDs on eu-1: Linkerd's certificates come from cert-manager, so the cert-manager addon must run on every cluster Linkerd does (vela addon enable cert-manager --clusters=eu-1)"}
}

"checks every cluster Linkerd goes to, naming the one in the way": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "eu-1", "eu-1"]}).out
		"vela/kube": "#Read": [(_identity & {_cluster: "eu-1", _meta: annotations: "linkerd.io/created-by": "linkerd/cli edge-26.10.1"}).out, (_certManager & {_cluster: "eu-1"}).out, (_identity & {}).out, (_certManager & {}).out]
	}
	expect: {phase: "failed", message: =~"^cluster eu-1 already runs Linkerd, installed by the linkerd CLI"}
}

"passes several clusters, naming them": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "eu-1"]}).out
		"vela/kube": "#Read": [(_identity & {_cluster: "eu-1"}).out, (_certManager & {_cluster: "eu-1"}).out, (_identity & {}).out, (_certManager & {}).out]
	}
	expect: {phase: "succeeded", message: "Nothing in Linkerd's way on local, eu-1"}
}

"a read that fails for another reason fails the step, naming it": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#Read": [{$params: {cluster: "", value: kind: "Deployment"}, $returns: err: "forbidden"}, (_certManager & {}).out]
	}
	expect: {phase: "failed", message: "can't read cluster local's Linkerd identity Deployment: forbidden"}
}
