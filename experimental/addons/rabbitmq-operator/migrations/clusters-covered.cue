import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let App = "addon-rabbitmq-operator"

// The addon's ResourceTrackers, which only the hub holds: each cluster 1.x placed its HelmRelease on.
_trackers: kube.#List & {$params: {
	resource: {apiVersion: "core.oam.dev/v1beta1", kind: "ResourceTracker"}
	filter: matchingLabels: {"app.oam.dev/name": App, "app.oam.dev/namespace": "vela-system"}
}}
// The addon's Application as this upgrade wrote it: the clusters it now places the operators on.
_app: kube.#Read & {$params: value: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", metadata: {name: App, namespace: "vela-system"}}}

if _trackers.$returns != _|_ if _app.$returns != _|_ {
	let T = _trackers.$returns
	let Items = [if T.err == _|_ if T.values != _|_ if T.values.items != _|_ for t in T.values.items {t}]
	let Placed = [for t in Items if t.spec.managedResources != _|_ for r in t.spec.managedResources
		if r.kind == "HelmRelease" if r.component != _|_ if r.component == "rabbitmq-operator" {
			[if r.cluster != _|_ if r.cluster != "" {r.cluster}, "local"][0]
		}]
	let Policies = [if _app.$returns.err == _|_ if _app.$returns.value.spec.policies != _|_ for p in _app.$returns.value.spec.policies if p.type == "topology" {p}]
	let Want = [for p in Policies if p.properties.clusters != _|_ for c in p.properties.clusters {c}]
	let Missing = [for i, c in Placed if len([for w in Want if w == c {w}]) == 0 if len([for j, d in Placed if j < i if d == c {d}]) == 0 {c}]

	// A spoke holds no trackers and no Application: nothing to compare there.
	if len(Items) > 0 if len(Policies) > 0 if len(Missing) > 0 {
		uncovered: builtin.#Fail & {$params: message: "1.x installed the operator on cluster \(strings.Join(Missing, ", ")), which clusters doesn't list. Upgrading would remove it there and leave its RabbitMQ clusters with no operator. List it in clusters, or set clusters to what you want and move those brokers first. Nothing was changed"}
	}
}
