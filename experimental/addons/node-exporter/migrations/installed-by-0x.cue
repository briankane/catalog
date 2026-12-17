import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// What 0.3.0 ran under the names the chart uses. One already gone is nothing to clear.
_objects: [
	{apiVersion: "apps/v1", kind: "DaemonSet"},
	{apiVersion: "v1", kind: "Service"},
]

_reads: {
	for o in _objects {
		(o.kind): kube.#Read & {$params: value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: "node-exporter", namespace: context.namespace}}}
	}
}

// $returns is filled only once a read has run; before then, a missing err means nothing.
_read: [for k, r in _reads if r.$returns != _|_ {k}]
_found: {for k, r in _reads if r.$returns != _|_ if r.$returns.err == _|_ {(k): r.$returns.value.metadata}}
// 0.3.0's carry its Application's name; the chart's, on any installer, carry Helm's chart label.
_foreign: [for k, m in _found
	let L = [if m.labels != _|_ {m.labels}, {}][0]
	let App = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"]}, ""][0]
	if App != "addon-node-exporter" if L["helm.sh/chart"] == _|_ {"\(k) node-exporter is not the 0.3.0 addon's"}]

if len(_read) == len(_objects) if len(_foreign) > 0 {
	stop: builtin.#Fail & {$params: message: "node-exporter 0.3.0's exporter in \(context.namespace) shares its names with objects it didn't make, so clearing it for the chart would delete them: \(strings.Join(_foreign, "; ")). Set namespace to where 0.3.0 runs node-exporter, or move them, and the upgrade carries on, or run it again if it has stopped"}
}
