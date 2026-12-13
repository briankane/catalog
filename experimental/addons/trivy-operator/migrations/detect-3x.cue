import "vela/kube"

parameter: {}

// fluxcd 3.x serves HelmRelease v2beta1, 4.x v2beta2 and v2, so each is read.
_reads: {
	for v in ["v2", "v2beta2", "v2beta1"] {
		(v): kube.#Read & {$params: value: {
			apiVersion: "helm.toolkit.fluxcd.io/\(v)"
			kind:       "HelmRelease"
			metadata: {name: "aqua-trivy-system-helm", namespace: context.namespace}
		}}
	}
}
// $returns is filled only once a read has run; before then, a missing err means nothing.
_found: [for _, r in _reads if r.$returns != _|_ if r.$returns.err == _|_ {r.$returns.value}]
_old: [for h in _found if h.metadata.labels != _|_ if h.metadata.labels["app.oam.dev/name"] != _|_ if h.metadata.labels["app.oam.dev/name"] == "addon-trivy-operator" if h.spec.chart.spec.chart == "trivy-operator" {h}]
version: [if len(_old) > 0 {"3.1.2"}, ""][0]
