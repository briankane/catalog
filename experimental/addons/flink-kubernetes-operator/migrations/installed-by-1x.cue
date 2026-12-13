import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// 1.4.0 installed through the fluxcd addon's helm component flink-operator-helm, whose HelmRelease sits in the
// namespace parameter. Its fluxcd addon served the HelmRelease as v2beta1; once fluxcd is 4.0 or later, Flux serves
// only v2.
_beta: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2beta1", kind: "HelmRelease", metadata: {name: "flink-operator-helm", namespace: context.namespace}}}
// $returns is filled only once a read has run; before then, a missing err means nothing.
_betaFound: [if _beta.$returns != _|_ if _beta.$returns.err == _|_ {true}, false][0]
then: {
	if _beta.$returns != _|_ if _beta.$returns.err != _|_ {
		ga: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease", metadata: {name: "flink-operator-helm", namespace: context.namespace}}}
	}
}
_gaFound: [if then.ga != _|_ if then.ga.$returns != _|_ if then.ga.$returns.err == _|_ {true}, false][0]
_found: _betaFound || _gaFound
_hr: [if _betaFound {_beta.$returns.value}, if _gaFound {then.ga.$returns.value}, {}][0]
_labels: [if _found if _hr.metadata.labels != _|_ {_hr.metadata.labels}, {}][0]
_owner: [if _labels["app.oam.dev/name"] != _|_ {_labels["app.oam.dev/name"]}, ""][0]
_chart: [if _found if _hr.spec.chart.spec.chart != _|_ {_hr.spec.chart.spec.chart}, ""][0]
_problems: [
	if _found if _owner != "addon-flink-kubernetes-operator" {"it belongs to \([if _owner != "" {_owner}, "no Application"][0]), not addon-flink-kubernetes-operator"},
	if _found if _chart != "flink-kubernetes-operator" {"it installs the chart \(_chart), not flink-kubernetes-operator"},
]
if len(_problems) > 0 {
	stop: builtin.#Fail & {$params: message: "the HelmRelease \(context.namespace)/flink-operator-helm isn't the 1.4.0 addon's, so the addon won't take its release over: \(strings.Join(_problems, "; ")). Set namespace to where 1.4.0 runs the operator, or move that HelmRelease out of the way first"}
}
