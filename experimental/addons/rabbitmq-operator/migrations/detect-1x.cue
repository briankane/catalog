import "vela/kube"

parameter: {}

let Own = "addon-rabbitmq-operator"

// 1.x's HelmRelease, at either version Flux serves it, wherever its namespace parameter put it.
_releases: {
	for v in ["v2", "v2beta1"] {
		(v): kube.#List & {$params: {
			resource: {apiVersion: "helm.toolkit.fluxcd.io/\(v)", kind: "HelmRelease"}
			filter: matchingLabels: "app.oam.dev/name": Own
		}}
	}
}
// The operators the release made outlive the HelmRelease until Flux has uninstalled it, so a pre phase that restarts
// after retire-1x deleted it still finds 1.x.
_deployments: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "Deployment"}}

if len([for _, r in _releases if r.$returns != _|_ {r}]) == 2 if _deployments.$returns != _|_ {
	let Found = [for _, r in _releases if r.$returns.err == _|_ if r.$returns.values != _|_ if r.$returns.values.items != _|_ for h in r.$returns.values.items
		if h.spec.chart != _|_ if h.spec.chart.spec.chart == "rabbitmq-cluster-operator" {h.metadata.name}]
	let D = _deployments.$returns
	let Left = [if D.err == _|_ if D.values != _|_ if D.values.items != _|_ for d in D.values.items
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		if A["meta.helm.sh/release-name"] != _|_ if A["meta.helm.sh/release-name"] == "rabbitmq-operator"
		let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
		if L["app.kubernetes.io/name"] != _|_ if L["app.kubernetes.io/name"] =~ "^(rabbitmq-cluster-operator|rmq-messaging-topology-operator)$" {d.metadata.name}]

	// Any 1.x: 1.0.0 and the 1.0.1 that only moved its images to bitnamilegacy install the same.
	if len(Found)+len(Left) > 0 {
		version: "1.0.0"
	}
}
