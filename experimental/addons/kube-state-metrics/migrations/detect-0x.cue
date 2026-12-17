import "vela/kube"

parameter: {}

_d: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "kube-state-metrics", namespace: context.namespace}}}
// $returns is filled only once the read has run; before then, a missing err means nothing.
_labels: [if _d.$returns != _|_ if _d.$returns.err == _|_ if _d.$returns.value.metadata.labels != _|_ {_d.$returns.value.metadata.labels}, {}][0]
// The chart's Deployment, installed by the vela installer, carries the same Application labels: Helm's marks it apart.
_old: [if _labels["app.oam.dev/name"] != _|_ if _labels["app.oam.dev/component"] != _|_ if _labels["helm.sh/chart"] == _|_ {
	_labels["app.oam.dev/name"] == "addon-kube-state-metrics" && _labels["app.oam.dev/component"] == "kube-state-metrics"
}, false][0]
version: [if _old {"0.3.1"}, ""][0]
