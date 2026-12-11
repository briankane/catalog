import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_l: kube.#List & {$params: resource: {apiVersion: "vector.oam.dev/v1alpha1", kind: "Config"}}

// $returns is filled only once the list has run; a cluster that never had the CRD lists it as an error, so nothing.
_items: [if _l.$returns != _|_ if _l.$returns.err == _|_ for o in *_l.$returns.values.items | [] {o}]
#Named: {
	o: {...}
	let N = "\(o.metadata.namespace)/\(o.metadata.name)"
	out: [if o.metadata.labels != _|_ if o.metadata.labels["app.oam.dev/name"] != _|_ {"\(N) (Application \(o.metadata.labels["app.oam.dev/name"]))"}, N][0]
}
_named: [for o in _items {(#Named & {"o": o}).out}]

if _l.$returns != _|_ if len(_named) > 0 {
	stop: builtin.#Fail & {$params: message: "the upgrade removes vector-controller and its Config CRD, which would delete these vector Configs and stop the logs they collect: \(strings.Join(_named, "; ")). Move each to the vector addon (the vector/v1alpha1/logs trait in place of stdout-logs, log-metrics in place of vector-config's log2metric) or delete it, and the upgrade carries on, or run it again if it has stopped"}
}
