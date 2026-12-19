import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_apiService: kube.#Read & {$params: value: {apiVersion: "apiregistration.k8s.io/v1", kind: "APIService", metadata: name: context.apiService}}
_storage: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "storage", namespace: context.namespace}}}

// Every read has run.
if _apiService.$returns != _|_ if _storage.$returns != _|_ {
	let A = _apiService.$returns
	let S = _storage.$returns
	let Conds = [if A.err == _|_ if A.value.status != _|_ if A.value.status.conditions != _|_ for c in A.value.status.conditions if c.type == "Available" {c}]
	let Available = len([for c in Conds if c.status == "True" {c}]) > 0
	let Want = [if S.err == _|_ if S.value.spec.replicas != _|_ {S.value.spec.replicas}, 1][0]
	let Ready = [if S.err == _|_ if S.value.status != _|_ if S.value.status.readyReplicas != _|_ {S.value.status.readyReplicas}, 0][0]
	let Why = [
		if A.err != _|_ {"no APIService \(context.apiService) yet: \(A.err)"},
		if S.err != _|_ {"no storage yet: \(S.err)"},
		if Ready < Want {"the storage is \(Ready) of \(Want) ready (kubectl -n \(context.namespace) describe pod -l app=storage), and meanwhile the cluster's API discovery fails for its group"},
		if !Available {"the APIService \(context.apiService) isn't available\([for c in Conds if c.message != _|_ {": \(c.message)"}, ""][0])"},
	]
	if len(Why) > 0 {
		waiting: builtin.#Fail & {$params: message: "Kubescape's storage isn't serving yet, \(Why[0]): waiting for it"}
	}
}
