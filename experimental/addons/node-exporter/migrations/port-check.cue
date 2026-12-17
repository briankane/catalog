import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_list: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "DaemonSet"}}

// $returns is filled only once the list has run.
if _list.$returns != _|_ {
	let R = _list.$returns
	let Items = [if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	// A DaemonSet takes the port on its nodes through a hostPort, which the host network sets to each container port.
	let Taken = [for d in Items
		let Spec = d.spec.template.spec
		let Host = [if Spec.hostNetwork != _|_ {Spec.hostNetwork}, false][0]
		let App = [if d.metadata.labels != _|_ if d.metadata.labels["app.oam.dev/name"] != _|_ {d.metadata.labels["app.oam.dev/name"]}, ""][0]
		// The addon's own: under its name in its namespace, or the vela installer's in a namespace it's leaving.
		let Ours = (d.metadata.namespace == context.namespace && d.metadata.name == "node-exporter") || App == "addon-node-exporter"
		let Ports = [for k in Spec.containers if k.ports != _|_ for p in k.ports
			let HostPort = [if p.hostPort != _|_ {p.hostPort}, 0][0]
			if (Host && p.containerPort == context.port) || HostPort == context.port {p}]
		if !Ours if len(Ports) > 0 {"\(d.metadata.namespace)/\(d.metadata.name)"}]

	if R.err != _|_ {
		listFailed: builtin.#Fail & {$params: message: "can't list the DaemonSets here: \(R.err)"}
	}
	if R.err == _|_ if len(Taken) > 0 {
		taken: builtin.#Fail & {$params: message: "this cluster already runs a DaemonSet on host port \(context.port): \(strings.Join(Taken, ", ")). Nothing was changed. If it is the prometheus addon's node exporter, turn nodeExporter off on the prometheus addon here; or leave this cluster out of clusters, or set port to one that's free"}
	}
}
