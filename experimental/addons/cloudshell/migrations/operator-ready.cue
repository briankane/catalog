import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.namespace

_deployment: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: context.deployment, namespace: NS}}}
_pods: kube.#List & {$params: {
	resource: {apiVersion: "v1", kind: "Pod"}
	filter: {namespace: NS, matchingLabels: "control-plane": context.deployment}
}}
_crd: kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: context.crd}}

if _deployment.$returns != _|_ if _pods.$returns != _|_ if _crd.$returns != _|_ {
	let G = _crd.$returns
	let Conds = [if G.err == _|_ if G.value.status != _|_ if G.value.status.conditions != _|_ for c in G.value.status.conditions {c}]
	let Established = len([for c in Conds if c.type == "Established" if c.status == "True" {c}]) > 0
	let D = _deployment.$returns
	let Want = [if D.err == _|_ if D.value.spec.replicas != _|_ {D.value.spec.replicas}, 1][0]
	// Replicas on the new template only, so an upgrade waits for its rollout.
	let Ready = [if D.err == _|_ if D.value.status != _|_ if D.value.status.readyReplicas != _|_ if D.value.status.updatedReplicas != _|_ if D.value.status.updatedReplicas >= Want {D.value.status.readyReplicas}, 0][0]
	let Pods = [if _pods.$returns.err == _|_ if _pods.$returns.values != _|_ if _pods.$returns.values.items != _|_ for p in _pods.$returns.values.items {p}]
	// What a waiting container says, such as ImagePullBackOff or CrashLoopBackOff.
	let Waits = [for p in Pods if p.status.containerStatuses != _|_ for c in p.status.containerStatuses if c.state.waiting != _|_ {
		"pod \(p.metadata.name) \([if c.state.waiting.reason != _|_ {c.state.waiting.reason}, "waiting"][0])"
	}]
	let Why = [
		if !Established {"CRD \(context.crd) isn't established yet"},
		if D.err != _|_ {"no Deployment \(NS)/\(context.deployment) yet: \(D.err)"},
		if Ready < Want && len(Waits) > 0 {"\(Ready) of \(Want) ready, \(Waits[0])"},
		if Ready < Want {"\(Ready) of \(Want) ready"},
	]
	if len(Why) > 0 {
		operator: builtin.#Fail & {$params: message: "the cloudtty operator isn't running yet: \(Why[0]): waiting for it"}
	}
}
