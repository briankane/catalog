import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.namespace

_deployment: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "vitess-operator", namespace: NS}}}
// The lock leader.Become takes, owned by the leading pod.
_lock: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "vitess-operator-lock", namespace: NS}}}
_pods: kube.#List & {$params: {
	resource: {apiVersion: "v1", kind: "Pod"}
	filter: {namespace: NS, matchingLabels: app: "vitess-operator"}
}}
_crds: {for i, n in context.crds {"\(i)": kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}}}}

if _deployment.$returns != _|_ if _lock.$returns != _|_ if _pods.$returns != _|_ if len([for _, r in _crds if r.$returns != _|_ {r}]) == len(context.crds) {
	let Pending = [for i, n in context.crds let G = _crds["\(i)"].$returns
		let Conds = [if G.err == _|_ if G.value.status != _|_ if G.value.status.conditions != _|_ for c in G.value.status.conditions {c}]
		if len([for c in Conds if c.type == "Established" if c.status == "True" {c}]) == 0 {n}]
	let D = _deployment.$returns
	let Want = [if D.err == _|_ if D.value.spec.replicas != _|_ {D.value.spec.replicas}, 1][0]
	let Ready = [if D.err == _|_ if D.value.status != _|_ if D.value.status.readyReplicas != _|_ {D.value.status.readyReplicas}, 0][0]
	let Pods = [if _pods.$returns.err == _|_ if _pods.$returns.values != _|_ if _pods.$returns.values.items != _|_ for p in _pods.$returns.values.items {p}]
	// What a waiting container says, such as ImagePullBackOff.
	let Waits = [for p in Pods if p.status.containerStatuses != _|_ for c in p.status.containerStatuses if c.state.waiting != _|_ {
		let Why = [if c.state.waiting.reason != _|_ {c.state.waiting.reason}, "waiting"][0]
		let Arm = [if Why =~ "ImagePull|ErrImage" {": Vitess publishes amd64 images only, so on an arm64 node the pull finds no image for it. Select amd64 nodes with nodeSelector"}, ""][0]
		"pod \(p.metadata.name) \(Why)\(Arm)"
	}]
	let Why = [
		if len(Pending) > 0 {"CRD \(strings.Join(Pending, ", ")) isn't established yet"},
		if D.err != _|_ {"no operator Deployment yet: \(D.err)"},
		if Ready < Want && len(Waits) > 0 {"operator \(Ready) of \(Want) ready, \(Waits[0])"},
		if Ready < Want {"operator \(Ready) of \(Want) ready"},
		if _lock.$returns.err != _|_ {"the operator hasn't taken its leader lock yet (ConfigMap \(NS)/vitess-operator-lock)"},
	]
	if len(Why) > 0 {
		operator: builtin.#Fail & {$params: message: "vitess-operator isn't running yet: \(Why[0]): waiting for it"}
	}
}
