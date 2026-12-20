import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.namespace

_manager: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "DaemonSet", metadata: {name: "longhorn-manager", namespace: NS}}}
_nodes: kube.#List & {$params: {
	resource: {apiVersion: "longhorn.io/v1beta2", kind: "Node"}
	filter: namespace: NS
}}

// The conditions a node needs before a V1 volume attaches on it, in the order worth fixing them.
_required: ["Ready", "MountPropagation", "RequiredPackages", "KernelModulesLoaded", "Schedulable"]

// Only encrypted volumes need these, so a node lacking nothing else is ready.
_encryptionOnly: ["cryptsetup", "dm_crypt"]

if _manager.$returns != _|_ && _nodes.$returns != _|_ {
	let M = _manager.$returns
	let N = _nodes.$returns
	let MS = [if M.err == _|_ if M.value.status != _|_ {M.value.status}, {}][0]
	let Desired = [if MS.desiredNumberScheduled != _|_ {MS.desiredNumberScheduled}, 0][0]
	let Ready = [if MS.numberReady != _|_ {MS.numberReady}, 0][0]
	let Items = [if N.err == _|_ if N.values != _|_ if N.values.items != _|_ {N.values.items}, []][0]
	let Waiting = [for n in list.Sort(Items, {x: {}, y: {}, less: x.metadata.name < y.metadata.name})
		let Conds = [if n.status != _|_ if n.status.conditions != _|_ {n.status.conditions}, []][0]
		let Failing = [for t in _required for c in Conds if c.type == t if c.status != "True"
			let Msg = [if c.message != _|_ if c.message != "" {c.message}, if c.reason != _|_ {c.reason}, "not ready"][0]
			// What Longhorn lists as missing, between brackets: "Kernel modules [dm_crypt] are not loaded".
			let Listed = [if strings.Contains(Msg, "[") if strings.Contains(Msg, "]") {strings.Fields(strings.Split(strings.Split(Msg, "[")[1], "]")[0])}, []][0]
			if len(Listed) == 0 || len([for x in Listed if !list.Contains(_encryptionOnly, x) {x}]) > 0 {
				// open-iscsi 2.1.12 breaks attachment, which shows as missing iSCSI on the node.
				let Iscsi = [if strings.Contains(strings.ToLower(Msg), "iscsi") {"; if open-iscsi is installed, it must not be 2.1.12, which breaks attachment (2.1.11 or 2.1.13 and later)"}, ""][0]
				"\(t): \(Msg)\(Iscsi)"
			}]
		let Missing = [for t in _required if len([for c in Conds if c.type == t {c}]) == 0 {t}]
		let Why = [for f in Failing {f}, if len(Missing) > 0 {"no \(Missing[0]) condition yet"}]
		if len(Why) > 0 {"node \(n.metadata.name) (\(Why[0]))"},
	]
	let Problems = [
		if M.err != _|_ {"no longhorn-manager DaemonSet yet: \(M.err)"},
		if M.err == _|_ if Desired == 0 {"longhorn-manager is scheduled on no node: check tolerations and nodeSelector against the nodes"},
		if M.err == _|_ if Ready < Desired {"longhorn-manager ready on \(Ready) of \(Desired) nodes: kubectl -n \(NS) describe daemonset longhorn-manager"},
		if N.err != _|_ {"can't list Longhorn's nodes: \(N.err)"},
		if N.err == _|_ if len(Items) == 0 {"Longhorn has registered no node yet"},
		if len(Waiting) > 0 {"\(len(Waiting)) of \(len(Items)) Longhorn nodes aren't ready, first \(Waiting[0]). longhornctl check preflight names what each node lacks"},
	]
	if len(Problems) > 0 {
		nodes: builtin.#Fail & {$params: message: "\(Problems[0]): waiting for them"}
	}
}
