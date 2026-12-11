import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// What 0.4.4 ran that the chart takes over, and the Deployment the takeover recreates.
_name: [if context.releaseName != _|_ {context.releaseName}, "grafana"][0]
_objects: [
	{apiVersion: "v1", kind: "Service", name: _name},
	{apiVersion: "v1", kind: "ServiceAccount", name: _name},
	{apiVersion: "apps/v1", kind: "Deployment", name: _name},
]

_reads: {
	for o in _objects {
		"\(o.kind) \(o.name)": kube.#Read & {$params: value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: o.name, namespace: context.namespace}}}
	}
}

// $returns is filled only once a read has run; before then, a missing err means nothing.
_read: [for k, r in _reads if r.$returns != _|_ {k}]
_found: {for k, r in _reads if r.$returns != _|_ if r.$returns.err == _|_ {(k): r.$returns.value.metadata}}
_missing: [for k, r in _reads if r.$returns != _|_ if r.$returns.err != _|_ {"\(k) is missing"}]
_label: {
	for k, m in _found {
		(k): [if m.labels != _|_ if m.labels["app.oam.dev/name"] != _|_ {m.labels["app.oam.dev/name"]}, ""][0]
	}
}
_foreign: [for k, n in _label if n != "addon-grafana" {"\(k) is not the 0.4.4 addon's"}]
// A takeover already under way stamped these for the release and recreates the Deployment, so a retry checks nothing.
_started: len([for k, m in _found if m.annotations != _|_ if m.annotations["meta.helm.sh/release-name"] != _|_ if m.annotations["meta.helm.sh/release-name"] == _name {k}]) > 0

if len(_read) == len(_objects) if !_started {
	_problems: [for p in _missing {p}, for p in _foreign {p}]
	if len(_problems) > 0 {
		stop: builtin.#Fail & {$params: message: "grafana 0.4.4's Grafana in \(context.namespace) isn't as the addon made it, so the chart can't take it over safely: \(strings.Join(_problems, "; ")). Set namespace to where 0.4.4 runs it, re-enable 0.4.4 to put them back and upgrade again, or disable 0.4.4 and enable this version fresh"}
	}
}
