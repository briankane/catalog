import "vela/test"

// The istio-check step, as the addon's workflow runs it ahead of the deploy, with the cluster's answers mocked.
_step: {
	definition: "../definitions/istio-check"
	_props: {...}
	parameter: {
		policies: ["deploy-istio"]
		namespace: "istio-system"
		removedRevisions: *[] | [...string]
		canaryRemoved: *false | bool
		toSidecar:     *false | bool
		from1x:        *false | bool
	} & _props
}

_placed: {
	_clusters: [...string]
	out: [{$params: policies: ["deploy-istio"], $returns: placements: [for c in _clusters {cluster: c, namespace: ""}]}]
}

// A list of kind _kind with labels _labels, on _cluster ("" for the hub), answered with _items.
_list: {
	_cluster: *"" | string
	_kind:    string
	_labels: {...}
	_items: *[] | [...{...}]
	out: {
		$params: {cluster: _cluster, resource: kind: _kind, filter: matchingLabels: _labels}
		$returns: values: items: _items
	}
}

_istiods: {
	_cluster: *"" | string
	_items: *[] | [...{...}]
	let Cluster = _cluster
	let Found = _items
	out: (_list & {_cluster: Cluster, _kind: "Deployment", _labels: app: "istiod", _items: Found}).out
}

_ours: {metadata: {name: "istiod-1-32", namespace: "istio-system"}}

// A pod with a sidecar from revision _rev. The injector writes the revision it came from in sidecar.istio.io/status;
// the pod's istio.io/rev label is whatever its template asked for, a tag such as canary as often as a revision.
_pod: {
	_ns:   string
	_name: string
	_rev:  *"1-31" | string
	_tag:  *"canary" | string
	out: {metadata: {
		name:      _name
		namespace: _ns
		labels: {"istio.io/rev": _tag, "security.istio.io/tlsMode": "istio"}
		annotations: "sidecar.istio.io/status": "{\"initContainers\":[\"istio-init\"],\"containers\":[\"istio-proxy\"],\"volumes\":[\"istio-envoy\"],\"imagePullSecrets\":null,\"revision\":\"\(_rev)\"}"
	}}
}

// No HelmRelease from 1.0.2: neither Flux API version has one.
_no1x: [
	{$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease"}, $returns: err: "helmreleases.helm.toolkit.fluxcd.io \"istio\" not found"},
	{$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2beta1", kind: "HelmRelease"}, $returns: err: "no matches for kind \"HelmRelease\" in version \"helm.toolkit.fluxcd.io/v2beta1\""},
]

"passes a cluster with only this addon's istiod": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [(_istiods & {_items: [_ours]}).out]
	}
	expect: {phase: "succeeded", message: "Nothing in Istio's way on local"}
}

"refuses an istiod from a plain Helm install, naming it": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [(_istiods & {_items: [{metadata: {name: "istiod", namespace: "istio-system", annotations: {"meta.helm.sh/release-name": "istiod", "meta.helm.sh/release-namespace": "istio-system"}}}]}).out]
	}
	expect: {
		phase:   "failed"
		message: "cluster local already runs istiod istio-system/istiod, from Helm release istio-system/istiod. Two control planes would both inject and validate: use the one there with chartInstall=false, which installs the definitions alone, or remove it first"
	}
}

"refuses one from istioctl or the Istio operator": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [(_istiods & {_items: [{metadata: {name: "istiod", namespace: "istio-system", labels: "install.operator.istio.io/owning-resource": "installed-state"}}]}).out]
	}
	expect: {phase: "failed", message: =~"already runs istiod istio-system/istiod, from istioctl or the Istio operator"}
}

"refuses an istiod of this addon's naming in another namespace": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [(_istiods & {_items: [{metadata: {name: "istiod-1-32", namespace: "mesh"}}]}).out]
	}
	expect: {phase: "failed", message: =~"already runs istiod mesh/istiod-1-32, applied by hand"}
}

"checks every cluster Istio goes to, naming the one in the way": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "eu-1", "eu-1"]}).out
		"vela/kube": "#List": [(_istiods & {_cluster: "eu-1", _items: [{metadata: {name: "istiod", namespace: "istio-system"}}]}).out, (_istiods & {_items: [_ours]}).out]
	}
	expect: {phase: "failed", message: =~"^cluster eu-1 already runs istiod istio-system/istiod"}
}

"passes several clusters, naming them": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "eu-1"]}).out
		"vela/kube": "#List": [(_istiods & {}).out, (_istiods & {_cluster: "eu-1"}).out]
	}
	expect: {phase: "succeeded", message: "Nothing in Istio's way on local, eu-1"}
}

"refuses removing a revision pods still run on, naming where, but not counting Istio's own": test.#WorkflowStepExec & _step & {
	_props: removedRevisions: ["1-31"]
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [
			(_istiods & {_items: [_ours, {metadata: {name: "istiod-1-31", namespace: "istio-system"}}]}).out,
			(_list & {_kind: "Pod", _labels: "security.istio.io/tlsMode": "istio", _items: [
				(_pod & {_ns: "shop", _name: "web-1"}).out,
				(_pod & {_ns: "shop", _name: "web-2", _tag: "default"}).out,
				(_pod & {_ns: "orders", _name: "api-1", _tag: "1-31"}).out,
				(_pod & {_ns: "payments", _name: "pay-1", _rev: "1-32"}).out,
				(_pod & {_ns: "istio-system", _name: "gateway-abc"}).out,
			]}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/rev": "1-31"}).out,
		]
	}
	expect: {
		phase:   "failed"
		message: "cluster local still runs 3 pods on Istio revision 1-31 (in orders, shop), which is going: move their workloads to the revision that stays (the mesh trait's revision default, or no istio.io/rev=canary on the namespace) and restart them, such as kubectl rollout restart deployment -n shop, then upgrade again"
	}
}

"refuses removing a revision namespaces are labelled for": test.#WorkflowStepExec & _step & {
	_props: removedRevisions: ["1-31"]
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [
			(_istiods & {_items: [_ours]}).out,
			(_list & {_kind: "Pod", _labels: "security.istio.io/tlsMode": "istio"}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/rev": "1-31", _items: [{metadata: name: "shop"}]}).out,
		]
	}
	expect: {phase: "failed", message: "cluster local has namespaces labelled istio.io/rev=1-31 (shop), which is going: label them istio.io/rev=default first, as their new pods would get no sidecar"}
}

"refuses clearing the canary while namespaces are labelled for it": test.#WorkflowStepExec & _step & {
	_props: {removedRevisions: ["1-31"], canaryRemoved: true}
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [
			(_istiods & {_items: [_ours]}).out,
			(_list & {_kind: "Pod", _labels: "security.istio.io/tlsMode": "istio"}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/rev": "1-31"}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/rev": "canary", _items: [{metadata: name: "orders"}]}).out,
		]
	}
	expect: {phase: "failed", message: =~"^cluster local has namespaces labelled istio.io/rev=canary \\(orders\\), which is going"}
}

"names one pod as one": test.#WorkflowStepExec & _step & {
	_props: {removedRevisions: ["1-32"], canaryRemoved: true}
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [
			(_istiods & {_items: [_ours]}).out,
			(_list & {_kind: "Pod", _labels: "security.istio.io/tlsMode": "istio", _items: [(_pod & {_ns: "orders", _name: "orders-1", _rev: "1-32"}).out]}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/rev": "1-32"}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/rev": "canary"}).out,
		]
	}
	expect: {
		phase:   "failed"
		message: =~"^cluster local still runs 1 pod on Istio revision 1-32 \\(in orders\\)"
	}
}

"passes a removal once nothing is left on the revision": test.#WorkflowStepExec & _step & {
	_props: {removedRevisions: ["1-31"], canaryRemoved: true}
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [
			(_istiods & {_items: [_ours]}).out,
			(_list & {_kind: "Pod", _labels: "security.istio.io/tlsMode": "istio", _items: [(_pod & {_ns: "istio-system", _name: "gateway-x"}).out, (_pod & {_ns: "shop", _name: "web-1", _rev: "1-32"}).out]}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/rev": "1-31"}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/rev": "canary"}).out,
		]
	}
	expect: phase: "succeeded"
}

"refuses a switch to sidecar while workloads are in the ambient mesh": test.#WorkflowStepExec & _step & {
	_props: toSidecar: true
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [
			(_istiods & {_items: [_ours]}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/dataplane-mode": "ambient", _items: [{metadata: name: "shop"}]}).out,
			(_list & {_kind: "Pod", _labels: "istio.io/dataplane-mode": "ambient", _items: [(_pod & {_ns: "orders", _name: "api-1"}).out]}).out,
		]
	}
	expect: {
		phase:   "failed"
		message: "cluster local still has workloads in the ambient mesh (namespaces shop; pods in orders): take the istio.io/dataplane-mode label off them and restart them before switching to sidecar, or their traffic goes to a ztunnel that is no longer there"
	}
}

"passes a switch to sidecar with nothing in ambient": test.#WorkflowStepExec & _step & {
	_props: toSidecar: true
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [
			(_istiods & {_items: [_ours]}).out,
			(_list & {_kind: "Namespace", _labels: "istio.io/dataplane-mode": "ambient"}).out,
			(_list & {_kind: "Pod", _labels: "istio.io/dataplane-mode": "ambient"}).out,
		]
	}
	expect: phase: "succeeded"
}

"refuses an upgrade from 1.0.2 while its HelmRelease is there, naming the guide": test.#WorkflowStepExec & _step & {
	_props: from1x: true
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": {
			"#List": [(_istiods & {_items: [{metadata: {name: "istiod", namespace: "istio-system", annotations: "meta.helm.sh/release-name": "istio-system-istio"}}]}).out]
			"#Read": [
				{$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease", metadata: {name: "istio", namespace: "vela-system"}}, $returns: err: "no matches for kind \"HelmRelease\" in version \"helm.toolkit.fluxcd.io/v2\""},
				{$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2beta1", kind: "HelmRelease", metadata: {name: "istio", namespace: "vela-system"}}, $returns: value: {metadata: {name: "istio", namespace: "vela-system"}, spec: chart: spec: version: "1.11.1"}},
			]
		}
	}
	expect: {
		phase:   "failed"
		message: "cluster local still runs the Istio the istio addon 1.0.2 installed (HelmRelease vela-system/istio). No upgrade reaches 2.0.0 from it: reinstall as https://kubevela.io/addons/catalog/istio/upgrading#upgrading-from-102 says, then upgrade again"
	}
}

"passes an upgrade from 1.0.2 once its Istio is gone": test.#WorkflowStepExec & _step & {
	_props: from1x: true
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": {
			"#List": [(_istiods & {}).out]
			"#Read": _no1x
		}
	}
	expect: phase: "succeeded"
}

"fails on a cluster it can't read": test.#WorkflowStepExec & _step & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out
		"vela/kube": "#List": [{$params: cluster: "", $returns: err: "connection refused"}]
	}
	expect: {phase: "failed", message: "can't read cluster local's istiod Deployments: connection refused"}
}
