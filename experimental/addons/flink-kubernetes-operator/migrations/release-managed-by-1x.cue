import (
	"list"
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
_suspended: [if _found if _hr.spec.suspend != _|_ {_hr.spec.suspend}, false][0]
if _found if !_suspended if !list.Contains(context.planned, "takeover-1x") {
	stop: builtin.#Fail & {$params: message: "the 1.4.0 addon's HelmRelease \(context.namespace)/flink-operator-helm still manages this release: set migration.enabled=true for the addon to take it over, or take it over yourself first"}
}
