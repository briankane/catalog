import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// What 0.3.2 ran under the names the chart uses. One already gone is nothing to clear.
_objects: [
	{apiVersion: "apps/v1", kind: "Deployment"},
	{apiVersion: "v1", kind: "Service"},
	{apiVersion: "v1", kind: "ConfigMap"},
]

_reads: {
	for o in _objects {
		(o.kind): kube.#Read & {$params: value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: "loki", namespace: context.namespace}}}
	}
}

// $returns is filled only once a read has run; before then, a missing err means nothing.
_read: [for k, r in _reads if r.$returns != _|_ {k}]
_found: {for k, r in _reads if r.$returns != _|_ if r.$returns.err == _|_ {(k): r.$returns.value.metadata}}
_owner: {
	for k, m in _found {
		(k): [if m.labels != _|_ if m.labels["app.oam.dev/name"] != _|_ {m.labels["app.oam.dev/name"]}, ""][0]
	}
}
_foreign: [for k, n in _owner if n != "addon-loki" {"\(k) loki is not the 0.3.2 addon's"}]

if len(_read) == len(_objects) if len(_foreign) > 0 {
	stop: builtin.#Fail & {$params: message: "loki 0.3.2's Loki in \(context.namespace) shares its names with objects it didn't make, so clearing it for the chart would delete them: \(strings.Join(_foreign, "; ")). Set namespace to where 0.3.2 runs Loki, or move them, and the upgrade carries on, or run it again if it has stopped"}
}
