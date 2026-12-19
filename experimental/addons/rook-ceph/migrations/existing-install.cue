import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every Deployment Rook's manifests and chart label as its operator, in any namespace.
_operators: kube.#List & {$params: {
	resource: {apiVersion: "apps/v1", kind: "Deployment"}
	filter: matchingLabels: app: "rook-ceph-operator"
}}

if _operators.$returns != _|_ {
	let R = _operators.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	// The addon's own operator, and one a plain helm install of the rook-ceph release left in its namespace, which the
	// shared install takes over in place.
	let Foreign = [for d in Items
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
		let Ours = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"] == "addon-rook-ceph"}, false][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		if !Ours
		if d.metadata.namespace != context.operatorNamespace || Release != "rook-ceph" {
			"Deployment \(d.metadata.namespace)/\(d.metadata.name)\([if Release != "" {" (Helm release \(Release))"}, ""][0])"
		}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(R.err)"}
	}
	if R.err == _|_ if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs a Rook operator that the rook-ceph addon can't take over: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first"}
	}
}
