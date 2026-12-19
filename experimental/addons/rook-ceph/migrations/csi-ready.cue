import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.operatorNamespace

// Each driver's controller Deployment and node plugin DaemonSet, as the CSI operator names them after the driver.
_reads: {
	for i, d in context.drivers {
		"\(i)-ctrl": kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "\(d)-ctrlplugin", namespace: NS}}}
		"\(i)-node": kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "DaemonSet", metadata: {name: "\(d)-nodeplugin", namespace: NS}}}
	}
}

// Every read has run.
if len([for _, r in _reads if r.$returns != _|_ {r}]) == 2*len(context.drivers) {
	let Waiting = [
		for i, d in context.drivers
		let C = _reads["\(i)-ctrl"].$returns
		let N = _reads["\(i)-node"].$returns
		let CS = [if C.err == _|_ if C.value.status != _|_ {C.value.status}, {}][0]
		let NSt = [if N.err == _|_ if N.value.status != _|_ {N.value.status}, {}][0]
		let Want = [if C.err == _|_ if C.value.spec.replicas != _|_ {C.value.spec.replicas}, 1][0]
		let Ready = [if CS.readyReplicas != _|_ {CS.readyReplicas}, 0][0]
		let Desired = [if NSt.desiredNumberScheduled != _|_ {NSt.desiredNumberScheduled}, 0][0]
		let NodeReady = [if NSt.numberReady != _|_ {NSt.numberReady}, 0][0]
		let Why = [
			if C.err != _|_ {"no controller yet: \(C.err)"},
			if N.err != _|_ {"no node plugin yet: \(N.err)"},
			if Ready < Want {"controller \(Ready) of \(Want) ready"},
			if Desired == 0 {"node plugin scheduled on no node: check its tolerations (nodePluginTolerations) against the nodes' taints"},
			if NodeReady < Desired {"node plugin ready on \(NodeReady) of \(Desired) nodes: kubectl -n \(NS) describe daemonset \(d)-nodeplugin"},
		]
		if len(Why) > 0 {"\(d) (\(Why[0]))"},
	]
	if len(Waiting) > 0 {
		drivers: builtin.#Fail & {$params: message: "\(len(Waiting)) of \(len(context.drivers)) CSI drivers aren't ready yet, first \(Waiting[0]): waiting for them"}
	}
}
