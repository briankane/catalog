import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_deployment: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "velaux-server", namespace: "vela-system"}}}
_pods: kube.#List & {$params: {
	resource: {apiVersion: "v1", kind: "Pod"}
	filter: {namespace: "vela-system", matchingLabels: "app.oam.dev/component": "velaux-server"}
}}

if _deployment.$returns != _|_ if _pods.$returns != _|_ {
	let D = _deployment.$returns
	let Want = [if D.err == _|_ if D.value.spec.replicas != _|_ {D.value.spec.replicas}, 1][0]
	let Ready = [if D.err == _|_ if D.value.status != _|_ if D.value.status.updatedReplicas != _|_ if D.value.status.readyReplicas != _|_ if D.value.status.updatedReplicas >= Want {D.value.status.readyReplicas}, 0][0]
	let Pods = [if _pods.$returns.err == _|_ if _pods.$returns.values != _|_ if _pods.$returns.values.items != _|_ for p in _pods.$returns.values.items {p}]
	let Waits = [for p in Pods if p.status.containerStatuses != _|_ for c in p.status.containerStatuses if c.state.waiting != _|_ {
		"pod \(p.metadata.name) \([if c.state.waiting.reason != _|_ {c.state.waiting.reason}, "waiting"][0])"
	}]
	let Why = [
		if D.err != _|_ {"no Deployment vela-system/velaux-server yet: \(D.err)"},
		if Ready < Want && len(Waits) > 0 {"\(Ready) of \(Want) replicas ready, \(Waits[0])"},
		if Ready < Want {"\(Ready) of \(Want) replicas ready"},
	]
	if len(Why) > 0 {
		server: builtin.#Fail & {$params: message: "VelaUX isn't serving yet: \(Why[0]): waiting for it"}
	}
}
