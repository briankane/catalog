import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let Own = "addon-rabbitmq-operator"

_releases: {
	for v in ["v2", "v2beta1"] {
		(v): kube.#List & {$params: {
			resource: {apiVersion: "helm.toolkit.fluxcd.io/\(v)", kind: "HelmRelease"}
			filter: matchingLabels: "app.oam.dev/name": Own
		}}
	}
}
_deployments: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "Deployment"}}

if len([for _, r in _releases if r.$returns != _|_ {r}]) == 2 if _deployments.$returns != _|_ {
	// One HelmRelease, served at both versions where Flux serves both: deleted once, at the first.
	let Found = [for v, r in _releases if r.$returns.err == _|_ if r.$returns.values != _|_ if r.$returns.values.items != _|_ for h in r.$returns.values.items
		if h.spec.chart != _|_ if h.spec.chart.spec.chart == "rabbitmq-cluster-operator" {{version: v, value: h}}]
	let D = _deployments.$returns
	let Left = [if D.err == _|_ if D.values != _|_ if D.values.items != _|_ for d in D.values.items
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		if A["meta.helm.sh/release-name"] != _|_ if A["meta.helm.sh/release-name"] == "rabbitmq-operator"
		let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
		if L["app.kubernetes.io/name"] != _|_ if L["app.kubernetes.io/name"] =~ "^(rabbitmq-cluster-operator|rmq-messaging-topology-operator)$" {"\(d.metadata.namespace)/\(d.metadata.name)"}]
	if len(Found) > 0 if Found[0].value.metadata.deletionTimestamp == _|_ {
		delete: kube.#Delete & {$params: value: {
			apiVersion: "helm.toolkit.fluxcd.io/\(Found[0].version)"
			kind:       "HelmRelease"
			metadata: {name: Found[0].value.metadata.name, namespace: Found[0].value.metadata.namespace}
		}}
	}
	if len(Found) > 0 || len(Left) > 0 {
		wait: builtin.#ConditionalWait & {$params: {
			continue: false
			message: [if len(Left) > 0 {"waiting for Flux to uninstall 1.x's release: Deployment \(Left[0]) still runs"}, "waiting for Flux to uninstall 1.x's release"][0]
		}}
	}
}
