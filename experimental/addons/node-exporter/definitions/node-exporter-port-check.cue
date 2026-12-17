// The node-exporter addon's check before its chart, as a workflow step of the addon's: that no other DaemonSet takes
// the host port node_exporter needs, where it goes. A step definition, the one kind applied ahead of the Application.
import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

"node-exporter-port-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses to install node-exporter on the host network where another DaemonSet already takes its port on the nodes, for the node-exporter addon: two can't both schedule, so the second would sit Pending on every node."
}
template: {
	// Every cluster the policies place node-exporter on; none is the hub.
	_at: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
	_placed: [if _at.$returns != _|_ for p in _at.$returns.placements {p.cluster}]
	_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in _placed if !list.Contains(list.Slice(_placed, 0, i), c) {c}]

	listed: {for c in _clusters {
		(c): kube.#List & {$params: {
			// The hub reads as no cluster.
			cluster: [if c == "local" {""}, c][0]
			resource: {apiVersion: "apps/v1", kind: "DaemonSet"}
		}}
	}}

	_found: [for c in _clusters if listed[c].$returns != _|_ {
		let R = listed[c].$returns
		let Items = [if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
		// A DaemonSet takes the port on its nodes through a hostPort, which the host network sets to each container port.
		let Taken = [for d in Items
			let Spec = d.spec.template.spec
			let Host = [if Spec.hostNetwork != _|_ {Spec.hostNetwork}, false][0]
			let App = [if d.metadata.labels != _|_ if d.metadata.labels["app.oam.dev/name"] != _|_ {d.metadata.labels["app.oam.dev/name"]}, ""][0]
			// The addon's own: under its name in its namespace, or the vela installer's in a namespace it's leaving.
			let Ours = (d.metadata.namespace == parameter.namespace && d.metadata.name == "node-exporter") || App == "addon-node-exporter"
			let Ports = [for k in Spec.containers if k.ports != _|_ for p in k.ports
				let HostPort = [if p.hostPort != _|_ {p.hostPort}, 0][0]
				if (Host && p.containerPort == parameter.port) || HostPort == parameter.port {p}]
			if !Ours if len(Ports) > 0 {"\(d.metadata.namespace)/\(d.metadata.name)"}]
		cluster: c
		problem: [
			if R.err != _|_ {"can't list the DaemonSets on cluster \(c): \(R.err)"},
			if len(Taken) > 0 {"cluster \(c) already runs a DaemonSet on host port \(parameter.port): \(strings.Join(Taken, ", ")). Nothing was changed. If it is the prometheus addon's node exporter, turn nodeExporter off on the prometheus addon there; or leave \(c) out of clusters, or set port to one that's free"},
			"",
		][0]
	}]
	let Problems = [for f in _found if f.problem != "" {f.problem}]

	// The placements arrive after a first pass that has none, which mustn't read as no clusters at all.
	if _at.$returns != _|_ if len(_found) == len(_clusters) {
		if len(Problems) > 0 {
			fail: builtin.#Fail & {$params: message: Problems[0]}
		}
		if len(Problems) == 0 {
			message: builtin.#Message & {$params: message: "Host port \(parameter.port) is free for node-exporter on \(strings.Join(_clusters, ", "))"}
		}
	}

	parameter: {
		// +usage=The topology policies placing node-exporter; none is the hub alone
		policies: [...string]
		// +usage=The addon's namespace, where its own node-exporter runs
		namespace: string
		// +usage=The port node_exporter takes on each node
		port: int
	}
}
