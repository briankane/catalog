import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.controllerNamespace

// The controller, each CRD and each webhook configuration, by name.
_reads: {
	controller: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: context.controllerName, namespace: NS}}}
	for i, c in context.crds {
		"crd-\(i)": kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: c}}
	}
	for i, w in context.webhooks {
		"webhook-\(i)": kube.#Read & {$params: value: {apiVersion: "admissionregistration.k8s.io/v1", kind: w.kind, metadata: name: w.name}}
	}
}

// Every read has run.
if len([for _, r in _reads if r.$returns != _|_ {r}]) == 1+len(context.crds)+len(context.webhooks) {
	let C = _reads.controller.$returns
	let Want = [if C.err == _|_ if C.value.spec.replicas != _|_ {C.value.spec.replicas}, 1][0]
	let Ready = [if C.err == _|_ if C.value.status != _|_ if C.value.status.readyReplicas != _|_ {C.value.status.readyReplicas}, 0][0]
	let Unestablished = [for i, c in context.crds
		let R = _reads["crd-\(i)"].$returns
		let Conds = [if R.err == _|_ if R.value.status != _|_ if R.value.status.conditions != _|_ {R.value.status.conditions}, []][0]
		if len([for x in Conds if x.type == "Established" && x.status == "True" {x}]) == 0 {c}]
	let NoCA = [for i, w in context.webhooks
		let R = _reads["webhook-\(i)"].$returns
		let Hooks = [if R.err == _|_ if R.value.webhooks != _|_ {R.value.webhooks}, []][0]
		let Missing = [for h in Hooks if [if h.clientConfig.caBundle != _|_ {h.clientConfig.caBundle}, ""][0] == "" {h.name}]
		if len(Hooks) == 0 || len(Missing) > 0 {w.name}]
	let Why = [
		if C.err != _|_ {"no controller yet (\(C.err))"},
		if Ready < Want {"controller \(Ready) of \(Want) ready: kubectl -n \(NS) describe deployment \(context.controllerName)"},
		if len(Unestablished) > 0 {"CRD \(Unestablished[0]) not established yet"},
		if len(NoCA) > 0 {"webhook configuration \(NoCA[0]) has no CA yet: the controller writes it once its certificate is ready"},
	]
	if len(Why) > 0 {
		notReady: builtin.#Fail & {$params: message: "LeaderWorkerSet isn't ready yet, \(Why[0]): waiting for it"}
	}
}
