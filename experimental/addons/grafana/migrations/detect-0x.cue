import "vela/kube"

parameter: {}

_name: [if context.releaseName != _|_ {context.releaseName}, "grafana"][0]
_d: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: _name, namespace: context.namespace}}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_labels: [if _d.$returns != _|_ if _d.$returns.err == _|_ if _d.$returns.value.metadata.labels != _|_ {_d.$returns.value.metadata.labels}, {}][0]
_old: [if _labels["app.oam.dev/name"] != _|_ if _labels["app.oam.dev/component"] != _|_ {
	_labels["app.oam.dev/name"] == "addon-grafana" && _labels["app.oam.dev/component"] == "grafana"
}, false][0]
version: [if _old {"0.4.4"}, ""][0]
