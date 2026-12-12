import "vela/kube"

parameter: {}

// 1.1.3's fluxcd addon served the HelmRelease as v2beta1; once fluxcd is 4.0 or later, Flux serves only v2.
_beta: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2beta1", kind: "HelmRelease", metadata: {name: "terraform-controller", namespace: "vela-system"}}}
// $returns is filled only once a read has run; before then, a missing err means nothing.
_betaFound: [if _beta.$returns != _|_ if _beta.$returns.err == _|_ {true}, false][0]
then: {
	if _beta.$returns != _|_ if _beta.$returns.err != _|_ {
		ga: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease", metadata: {name: "terraform-controller", namespace: "vela-system"}}}
	}
}
_gaFound: [if then.ga != _|_ if then.ga.$returns != _|_ if then.ga.$returns.err == _|_ {true}, false][0]
_found: _betaFound || _gaFound
_hr: [if _betaFound {_beta.$returns.value}, if _gaFound {then.ga.$returns.value}, {}][0]
// 1.1.3's is the fluxcd addon's helm component, installing chart terraform-controller for the addon's Application.
_chart: [if _found if _hr.spec.chart != _|_ if _hr.spec.chart.spec != _|_ if _hr.spec.chart.spec.chart != _|_ {_hr.spec.chart.spec.chart}, ""][0]
_app: [if _found if _hr.metadata.labels != _|_ if _hr.metadata.labels["app.oam.dev/name"] != _|_ {_hr.metadata.labels["app.oam.dev/name"]}, ""][0]
_ours: _chart == "terraform-controller" && _app == "addon-terraform"
_suspended: [if _ours if _hr.spec.suspend != _|_ {_hr.spec.suspend}, false][0]
version: [if _ours if !_suspended {_hr.spec.chart.spec.version}, ""][0]
