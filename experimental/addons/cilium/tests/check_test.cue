import "vela/test"

// The cilium-check step, as the addon's workflow runs it ahead of the definitions, with the clusters' answers mocked.
_step: {
	definition: "../definitions/cilium-check"
	_props: {...}
	parameter: {
		clusters: *["local"] | [...string]
		namespace:  *"kube-system" | string
		minVersion: "1.18"
	} & _props
}

// An object on _cluster ("" for the hub), or the error the API server gives for it. A mock for the hub answers every
// cluster, so a case lists the other clusters' mocks first.
_read: {
	_cluster: *"" | string
	_kind:    string
	_name:    string
	_ns:      string
	_value: {...}
	_err: *"" | string
	out: {
		$params: {
			cluster: _cluster
			value: {kind: _kind, metadata: {name: _name, if _ns != "" {namespace: _ns}}}
		}
		if _err == "" {$returns: value: _value}
		if _err != "" {$returns: err: _err}
	}
}

_crd: {
	_cluster: *"" | string
	_name:    string
	_err:     *"" | string
	let C = _cluster
	let N = _name
	let E = _err
	out: (_read & {_cluster: C, _kind: "CustomResourceDefinition", _name: N, _ns: "", _err: E, _value: {metadata: name: N}}).out
}

_cnp: "ciliumnetworkpolicies.cilium.io"
_ccnp: "ciliumclusterwidenetworkpolicies.cilium.io"

_agentImage: "quay.io/cilium/cilium:v1.20.5@sha256:5b0cf1b3c4f1ad6e3b4c5f8a0b3f1e8c7d2a9b6e4f0c1d2e3f4a5b6c7d8e9f00"

// The agent DaemonSet, running _image, or missing when _err is set.
_agent: {
	_cluster: *"" | string
	_ns:      *"kube-system" | string
	_image:   *_agentImage | string
	_ready:   *1 | int
	_err:     *"" | string
	let C = _cluster
	let NS = _ns
	let E = _err
	out: (_read & {_cluster: C, _kind: "DaemonSet", _name: "cilium", _ns: NS, _err: E, _value: {
		metadata: {name: "cilium", namespace: NS}
		spec: template: spec: containers: [{name: "cilium-agent", image: _image}]
		status: {desiredNumberScheduled: 2, numberReady: _ready}
	}}).out
}

// Everything in place on _cluster.
_installed: {
	_cluster: *"" | string
	_image:   *_agentImage | string
	let C = _cluster
	let I = _image
	out: [(_crd & {_cluster: C, _name: _cnp}).out, (_crd & {_cluster: C, _name: _ccnp}).out, (_agent & {_cluster: C, _image: I}).out]
}

_notFound: {
	_what: string
	out:   "customresourcedefinitions.apiextensions.k8s.io \"\(_what)\" not found"
}

"passes a hub running Cilium, naming its version": test.#WorkflowStepExec & _step & {
	mocks: "vela/kube": "#Read": [(_crd & {_name: _cnp}).out, (_crd & {_name: _ccnp}).out, (_agent & {}).out]
	expect: {phase: "succeeded", message: "Cilium 1.20.5 on local"}
}

"passes with some agents not ready, as a node being drained shouldn't block the addon": test.#WorkflowStepExec & _step & {
	mocks: "vela/kube": "#Read": [(_crd & {_name: _cnp}).out, (_crd & {_name: _ccnp}).out, (_agent & {_ready: 0}).out]
	expect: phase: "succeeded"
}

"waits for the network policy CRD, saying the addon needs a Cilium the cluster already runs": test.#WorkflowStepExec & _step & {
	mocks: "vela/kube": "#Read": [
		(_crd & {_name: _cnp, _err: (_notFound & {_what: _cnp}).out}).out,
		(_crd & {_name: _ccnp, _err: (_notFound & {_what: _ccnp}).out}).out,
		(_agent & {_err: "daemonsets.apps \"cilium\" not found"}).out,
	]
	expect: {
		phase:   "running"
		message: "Waiting for Cilium on cluster local: ciliumnetworkpolicies.cilium.io isn't there. This addon adds definitions over a Cilium the cluster already runs as its CNI: install Cilium with the cluster, as https://kubevela.io/addons/catalog/cilium/guide shows, and the addon finishes by itself"
	}
}

"waits for the cluster-wide policy CRD alone": test.#WorkflowStepExec & _step & {
	mocks: "vela/kube": "#Read": [
		(_crd & {_name: _cnp}).out,
		(_crd & {_name: _ccnp, _err: (_notFound & {_what: _ccnp}).out}).out,
		(_agent & {}).out,
	]
	expect: {phase: "running", message: =~"^Waiting for Cilium on cluster local: ciliumclusterwidenetworkpolicies\\.cilium\\.io isn't there\\."}
}

"waits for the agent, naming the namespace it looked in": test.#WorkflowStepExec & _step & {
	_props: namespace: "cilium"
	mocks: "vela/kube": "#Read": [(_crd & {_name: _cnp}).out, (_crd & {_name: _ccnp}).out, (_agent & {_ns: "cilium", _err: "daemonsets.apps \"cilium\" not found"}).out]
	expect: {
		phase:   "running"
		message: "Waiting for Cilium on cluster local: its CRDs are there but no cilium agent DaemonSet runs in cilium. Set the addon's ciliumNamespace to where Cilium runs"
	}
}

"waits out a Cilium older than 1.18": test.#WorkflowStepExec & _step & {
	mocks: "vela/kube": "#Read": [(_crd & {_name: _cnp}).out, (_crd & {_name: _ccnp}).out, (_agent & {_image: "quay.io/cilium/cilium:v1.17.6"}).out]
	expect: {
		phase:   "running"
		message: "Waiting for Cilium on cluster local: it runs Cilium 1.17.6, past upstream support, and the addon needs 1.18 or later. Upgrade Cilium, and the addon finishes by itself"
	}
}

"reads the version from a tag pinned by digest": test.#WorkflowStepExec & _step & {
	mocks: "vela/kube": "#Read": [(_crd & {_name: _cnp}).out, (_crd & {_name: _ccnp}).out, (_agent & {_image: "quay.io/cilium/cilium:v1.17.6@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}).out]
	expect: {phase: "running", message: =~"it runs Cilium 1\\.17\\.6, past upstream support"}
}

"passes 1.18.0 and an image from a mirror": test.#WorkflowStepExec & _step & {
	mocks: "vela/kube": "#Read": [(_crd & {_name: _cnp}).out, (_crd & {_name: _ccnp}).out, (_agent & {_image: "registry.example.com:5000/cilium/cilium:v1.18.0"}).out]
	expect: {phase: "succeeded", message: "Cilium 1.18.0 on local"}
}

"passes an image whose tag names no version, without checking it": test.#WorkflowStepExec & _step & {
	mocks: "vela/kube": "#Read": [(_crd & {_name: _cnp}).out, (_crd & {_name: _ccnp}).out, (_agent & {_image: "quay.io/cilium/cilium@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}).out]
	expect: {phase: "succeeded", message: "Cilium of an unknown version on local"}
}

"says it can't read a cluster rather than calling Cilium missing": test.#WorkflowStepExec & _step & {
	mocks: "vela/kube": "#Read": [
		(_crd & {_name: _cnp, _err: "customresourcedefinitions.apiextensions.k8s.io \"ciliumnetworkpolicies.cilium.io\" is forbidden"}).out,
		(_crd & {_name: _ccnp}).out,
		(_agent & {}).out,
	]
	expect: {phase: "running", message: =~"^Can't read cluster local's ciliumnetworkpolicies\\.cilium\\.io: .*is forbidden$"}
}

"checks every cluster in clusters, naming the one without Cilium": test.#WorkflowStepExec & _step & {
	_props: clusters: ["local", "eu-1"]
	mocks: "vela/kube": "#Read": [
		(_crd & {_cluster: "eu-1", _name: _cnp, _err: (_notFound & {_what: _cnp}).out}).out,
		(_crd & {_cluster: "eu-1", _name: _ccnp, _err: (_notFound & {_what: _ccnp}).out}).out,
		(_agent & {_cluster: "eu-1", _err: "daemonsets.apps \"cilium\" not found"}).out,
		for r in (_installed & {}).out {r},
	]
	expect: {phase: "running", message: =~"^Waiting for Cilium on cluster eu-1: ciliumnetworkpolicies\\.cilium\\.io isn't there\\."}
}

"passes several clusters, naming each one's version": test.#WorkflowStepExec & _step & {
	_props: clusters: ["local", "eu-1"]
	mocks: "vela/kube": "#Read": [
		for r in (_installed & {_cluster: "eu-1", _image: "quay.io/cilium/cilium:v1.19.11"}).out {r},
		for r in (_installed & {}).out {r},
	]
	expect: {phase: "succeeded", message: "Cilium 1.20.5 on local, 1.19.11 on eu-1"}
}
