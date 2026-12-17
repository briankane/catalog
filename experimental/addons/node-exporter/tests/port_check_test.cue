import "vela/test"

_check: {
	definition: "../definitions/node-exporter-port-check"
	context: namespace: "vela-system"
	parameter: {policies: ["deploy-node-exporter"], namespace: *"o11y-system" | string, port: *9100 | int}
}

_placed: {
	_clusters: [...string]
	out: [{$params: policies: ["deploy-node-exporter"], $returns: placements: [for c in _clusters {cluster: c, namespace: ""}]}]
}
_local: mocks: "vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local"]}).out

// The hub's DaemonSets, as kube.#List returns them.
_on: {
	_items: [...{...}]
	out: mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: values: items: _items}]
}

// A DaemonSet of one container, on the host network or not, with the ports given.
_ds: {
	_name:      string
	_namespace: string
	_host:      *true | bool
	_labels: {...}
	_ports: [...{...}]
	out: {
		apiVersion: "apps/v1"
		kind:       "DaemonSet"
		metadata: {name: _name, namespace: _namespace, labels: _labels}
		spec: {
			selector: matchLabels: app: _name
			template: {
				metadata: labels: app: _name
				spec: {
					if _host {hostNetwork: true}
					containers: [{name: "node-exporter", image: "quay.io/prometheus/node-exporter:v1.13.1", ports: _ports}]
				}
			}
		}
	}
}

// The prometheus addon's bundled exporter: kube-prometheus-stack's subchart on the host network.
_bundled: (_ds & {_name: "prometheus-prometheus-node-exporter", _namespace: "monitoring", _labels: {}, _ports: [{name: "http-metrics", containerPort: 9100}]}).out

"nothing on the port, so the install goes ahead": test.#WorkflowStepExec & _check & _local & (_on & {_items: []}).out & {
	expect: {phase: "succeeded", message: "Host port 9100 is free for node-exporter on local"}
}

"refuses beside the prometheus addon's bundled node exporter, naming it and the ways out": test.#WorkflowStepExec & _check & _local & {
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: values: items: [_bundled]}]
	expect: {
		phase:   "failed"
		message: "cluster local already runs a DaemonSet on host port 9100: monitoring/prometheus-prometheus-node-exporter. Nothing was changed. If it is the prometheus addon's node exporter, turn nodeExporter off on the prometheus addon there; or leave local out of clusters, or set port to one that's free"
	}
}

"another port is free beside it": test.#WorkflowStepExec & _check & _local & {
	parameter: port: 9101
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: values: items: [_bundled]}]
	expect: {phase: "succeeded", message: "Host port 9101 is free for node-exporter on local"}
}

"a hostPort on the pod network takes the port too": test.#WorkflowStepExec & _check & _local & {
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: values: items: [(_ds & {_name: "agent", _namespace: "agents", _host: false, _labels: {}, _ports: [{containerPort: 8080, hostPort: 9100}]}).out]}]
	expect: {phase: "failed", message: =~"^cluster local already runs a DaemonSet on host port 9100: agents/agent\\."}
}

"the addon's own release is no obstacle": test.#WorkflowStepExec & _check & _local & {
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: values: items: [(_ds & {_name: "node-exporter", _namespace: "o11y-system", _labels: {}, _ports: [{name: "metrics", containerPort: 9100}]}).out]}]
	expect: phase: "succeeded"
}

"the addon's own, in the namespace it's moving from, is no obstacle either": test.#WorkflowStepExec & _check & _local & {
	parameter: namespace: "monitoring"
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: values: items: [(_ds & {_name: "node-exporter", _namespace: "o11y-system", _labels: "app.oam.dev/name": "addon-node-exporter", _ports: [{name: "metrics", containerPort: 9100}]}).out]}]
	expect: phase: "succeeded"
}

"0.3.0's exporter, on the pod network, takes no node port": test.#WorkflowStepExec & _check & _local & {
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: values: items: [(_ds & {_name: "node-exporter", _namespace: "o11y-system", _host: false, _labels: {}, _ports: [{containerPort: 9100}]}).out]}]
	expect: phase: "succeeded"
}

"checks every cluster node-exporter goes to, naming the one where the port is taken": test.#WorkflowStepExec & _check & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "spoke-eu", "spoke-eu"]}).out
		"vela/kube": "#List": [
			{$params: cluster: "", $returns: values: items: []},
			{$params: cluster: "spoke-eu", $returns: values: items: [_bundled]},
		]
	}
	expect: {
		phase:   "failed"
		message: =~"^cluster spoke-eu already runs a DaemonSet on host port 9100: monitoring/prometheus-prometheus-node-exporter\\. Nothing was changed\\. .*leave spoke-eu out of clusters"
	}
}

"passes on every cluster, naming them": test.#WorkflowStepExec & _check & {
	mocks: {
		"vela/multicluster": "#GetPlacementsFromTopologyPolicies": (_placed & {_clusters: ["local", "spoke-eu"]}).out
		"vela/kube": "#List": [
			{$params: cluster: "", $returns: values: items: []},
			{$params: cluster: "spoke-eu", $returns: values: items: []},
		]
	}
	expect: {phase: "succeeded", message: "Host port 9100 is free for node-exporter on local, spoke-eu"}
}

"fails on a cluster it can't list": test.#WorkflowStepExec & _check & _local & {
	mocks: "vela/kube": "#List": [{$params: cluster: "", $returns: err: "connection refused"}]
	expect: {phase: "failed", message: "can't list the DaemonSets on cluster local: connection refused"}
}
