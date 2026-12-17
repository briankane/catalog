import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_kubevirt: kube.#Read & {$params: value: {apiVersion: "kubevirt.io/v1", kind: "KubeVirt", metadata: {name: "kubevirt", namespace: "kubevirt"}}}
_cdi: kube.#Read & {$params: value: {apiVersion: "cdi.kubevirt.io/v1beta1", kind: "CDI", metadata: name: "cdi"}}
_nodes: kube.#List & {$params: resource: {apiVersion: "v1", kind: "Node"}}

// available is the custom resource's Available condition, as True or what it says instead.
#Available: {
	r: _
	let S = [if r.value.status != _|_ {r.value.status}, {}][0]
	let Conds = [if S.conditions != _|_ for x in S.conditions {x}]
	let Up = [for c in Conds if c.type == "Available" if c.status == "True" {c}]
	// An upgrade keeps the phase Deployed and the resource Available, and says Progressing until it's done.
	let Moving = [for c in Conds if c.type == "Progressing" if c.status == "True" {c}]
	let Phase = [if S.phase != _|_ {S.phase}, "not reported"][0]
	ok: len(Up) > 0 && len(Moving) == 0 && Phase == "Deployed"
	says: [if r.err != _|_ {r.err}, if len(Moving) > 0 {"upgrading"}, "phase \(Phase)"][0]
}

if _kubevirt.$returns != _|_ if _cdi.$returns != _|_ if _nodes.$returns != _|_ {
	let KV = #Available & {r: _kubevirt.$returns}
	let CDI = #Available & {r: _cdi.$returns}
	let Items = [if _nodes.$returns.values != _|_ if _nodes.$returns.values.items != _|_ {_nodes.$returns.values.items}, []][0]
	// virt-handler labels the nodes it runs on schedulable, and its device plugin offers /dev/kvm where the node has it.
	let Handled = [for n in Items if n.metadata.labels != _|_ if n.metadata.labels["kubevirt.io/schedulable"] != _|_ if n.metadata.labels["kubevirt.io/schedulable"] == "true" {n}]
	let KVM = [for n in Handled if n.status.allocatable != _|_ if n.status.allocatable["devices.kubevirt.io/kvm"] != _|_ if n.status.allocatable["devices.kubevirt.io/kvm"] != "0" {n}]

	if !KV.ok {
		kubevirt: builtin.#Fail & {$params: message: "KubeVirt isn't deployed here yet (\(KV.says)): waiting for it"}
	}
	if KV.ok if context.cdi if !CDI.ok {
		cdi: builtin.#Fail & {$params: message: "CDI isn't available here yet (\(CDI.says)): waiting for it"}
	}
	if KV.ok if len(Handled) == 0 {
		handler: builtin.#Fail & {$params: message: "no node runs KubeVirt's handler here yet: waiting for it"}
	}
	if KV.ok if len(Handled) > 0 if len(KVM) == 0 if !context.emulation {
		kvm: builtin.#Fail & {$params: message: "no node here offers /dev/kvm (0 of \(len(Items)) nodes). KubeVirt is installed, but no VM can start here. Set emulation=true for a test cluster, or leave this cluster out of clusters"}
	}
}
