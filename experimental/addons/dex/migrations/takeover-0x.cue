import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// 0.x's fluxcd addon served the HelmRelease as v2beta1; once fluxcd is 4.0 or later, Flux serves only v2.
_beta: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2beta1", kind: "HelmRelease", metadata: {name: "dex", namespace: context.namespace}}}
// $returns is filled only once a read has run; before then, a missing err means nothing.
_betaFound: [if _beta.$returns != _|_ if _beta.$returns.err == _|_ {true}, false][0]
then: {
	if _beta.$returns != _|_ if _beta.$returns.err != _|_ {
		ga: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease", metadata: {name: "dex", namespace: context.namespace}}}
	}
}
_gaFound: [if then.ga != _|_ if then.ga.$returns != _|_ if then.ga.$returns.err == _|_ {true}, false][0]
_found: _betaFound || _gaFound
_hr: [if _betaFound {_beta.$returns.value}, if _gaFound {then.ga.$returns.value}, {}][0]
// 0.x set no targetNamespace or releaseName, so Flux named the release after the HelmRelease alone: dex, the name every
// installer of this version gives it too. On flux the HelmRelease is this version's as well, resumed with its new spec.
if _found {
	_release: [if _hr.spec.releaseName != _|_ {_hr.spec.releaseName}, if _hr.spec.targetNamespace != _|_ {"\(_hr.spec.targetNamespace)-dex"}, "dex"][0]
	// Only the vela installer reads the release from the record; Flux and Argo CD take releaseName.
	if _release != "dex" if context.installWith != "vela" if context.releaseName == _|_ {
		stop: builtin.#Fail & {$params: message: "taking over the 0.x release \(_release) with installWith \(context.installWith) needs releaseName=\(_release)"}
	}
	suspend: kube.#Patch & {$params: {value: {apiVersion: _hr.apiVersion, kind: _hr.kind, metadata: {name: "dex", namespace: context.namespace}}, patch: spec: suspend: true}}
	record: kube.#Patch & {$params: {
		value: {apiVersion: "v1", kind: "ConfigMap", metadata: context.record}
		patch: data: release: _release
	}}
}
