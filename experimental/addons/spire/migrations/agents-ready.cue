import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_server: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: {name: "spire-server", namespace: context.serverNamespace}}}
_agents: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "DaemonSet", metadata: {name: "spire-agent", namespace: context.systemNamespace}}}
_bundle: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "spire-bundle", namespace: context.systemNamespace}}}

// Every read has run.
if _server.$returns != _|_ if _agents.$returns != _|_ if _bundle.$returns != _|_ {
	let S = _server.$returns
	let A = _agents.$returns
	let B = _bundle.$returns
	let SS = [if S.err == _|_ if S.value.status != _|_ {S.value.status}, {}][0]
	let AS = [if A.err == _|_ if A.value.status != _|_ {A.value.status}, {}][0]
	let Want = [if S.err == _|_ if S.value.spec.replicas != _|_ {S.value.spec.replicas}, 1][0]
	let Ready = [if SS.readyReplicas != _|_ {SS.readyReplicas}, 0][0]
	let Desired = [if AS.desiredNumberScheduled != _|_ {AS.desiredNumberScheduled}, 0][0]
	let AgentsReady = [if AS.numberReady != _|_ {AS.numberReady}, 0][0]
	let Bundle = [if B.err == _|_ if B.value.data != _|_ if B.value.data["bundle.spiffe"] != _|_ {B.value.data["bundle.spiffe"]}, ""][0]
	let Why = [
		if S.err != _|_ {"no server yet: \(S.err)"},
		if A.err != _|_ {"no agents yet: \(A.err)"},
		if Ready < Want {"server \(Ready) of \(Want) ready: kubectl -n \(context.serverNamespace) logs statefulset/spire-server -c spire-server"},
		if Desired == 0 {"the agents are scheduled on no node: check agentTolerations against the nodes' taints"},
		if AgentsReady < Desired {"agents ready on \(AgentsReady) of \(Desired) nodes, an agent stays unready until the server attests its node: kubectl -n \(context.systemNamespace) logs daemonset/spire-agent"},
		if Bundle == "" {"the server hasn't published its trust bundle to \(context.systemNamespace)/spire-bundle yet"},
	]
	if len(Why) > 0 {
		waiting: builtin.#Fail & {$params: message: "SPIRE isn't ready yet, \(Why[0]): waiting for it"}
	}
}
