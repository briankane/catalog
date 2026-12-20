import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.namespace
_client: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "DaemonSet", metadata: {name: "dragonfly-client", namespace: NS}}}
_scheduler: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: {name: "dragonfly-scheduler", namespace: NS}}}
_seed: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: {name: "dragonfly-seed-client", namespace: NS}}}
_pods: kube.#List & {$params: {
	resource: {apiVersion: "v1", kind: "Pod"}
	filter: {namespace: NS, matchingLabels: component: "client"}
}}
// Only in managed mode: p2p runs no manager, and its check may not read one.
_manager: {
	if context.managed {
		read: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "dragonfly-manager", namespace: NS}}}
	}
}

// Every read has run.
if _client.$returns != _|_ if _scheduler.$returns != _|_ if _seed.$returns != _|_ if _pods.$returns != _|_ if (!context.managed || _manager.read.$returns != _|_) {
	let C = _client.$returns
	let CS = [if C.err == _|_ if C.value.status != _|_ {C.value.status}, {}][0]
	let Desired = [if CS.desiredNumberScheduled != _|_ {CS.desiredNumberScheduled}, 0][0]
	let ClientsReady = [if CS.numberReady != _|_ {CS.numberReady}, 0][0]
	// #Ready is how many of a StatefulSet's or Deployment's replicas are ready, of how many it wants.
	#Ready: {
		r: _
		want: [if r.err == _|_ if r.value.spec.replicas != _|_ {r.value.spec.replicas}, 1][0]
		ready: [if r.err == _|_ if r.value.status != _|_ if r.value.status.readyReplicas != _|_ {r.value.status.readyReplicas}, 0][0]
	}
	let S = #Ready & {r: _scheduler.$returns}
	let P = #Ready & {r: _seed.$returns}
	let M = [if context.managed {#Ready & {r: _manager.read.$returns}}, {want: 0, ready: 0}][0]
	// A client pod held in an init container names its node, and dfinit's log says why.
	let Pods = [if _pods.$returns.err == _|_ if _pods.$returns.values.items != _|_ for p in _pods.$returns.values.items {p}]
	let Stuck = [for p in Pods
		let Inits = [if p.status.initContainerStatuses != _|_ for s in p.status.initContainerStatuses if !s.ready {s.name}]
		if len(Inits) > 0 {
			"\(*p.spec.nodeName | p.metadata.name) (in \(Inits[0]): kubectl -n \(NS) logs \(p.metadata.name) -c \(Inits[0]))"
		}]
	let Why = [
		if C.err != _|_ {"no client yet: \(C.err)"},
		if S.ready < S.want {"scheduler \(S.ready) of \(S.want) ready: kubectl -n \(NS) logs statefulset/dragonfly-scheduler"},
		if P.ready < P.want {"seed peers \(P.ready) of \(P.want) ready: kubectl -n \(NS) logs statefulset/dragonfly-seed-client"},
		if context.managed if M.ready < M.want {"manager \(M.ready) of \(M.want) ready, waiting for its database and cache: kubectl -n \(NS) logs deployment/dragonfly-manager"},
		if Desired == 0 {"the client is scheduled on no node: check nodeTolerations against the nodes' taints"},
		if len(Stuck) > 0 {"the client isn't running on \(strings.Join(Stuck, ", "))"},
		if ClientsReady < Desired {"the client is ready on \(ClientsReady) of \(Desired) nodes: kubectl -n \(NS) get pods -l component=client -o wide"},
	]
	if len(Why) > 0 {
		waiting: builtin.#Fail & {$params: message: "Dragonfly isn't ready yet, \(Why[0]): waiting for it"}
	}
}
