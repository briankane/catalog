import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every DaemonSet Longhorn's chart and manifests label as its manager, in any namespace.
_managers: kube.#List & {$params: {
	resource: {apiVersion: "apps/v1", kind: "DaemonSet"}
	filter: matchingLabels: app: "longhorn-manager"
}}

if _managers.$returns != _|_ {
	let R = _managers.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	// The addon's release in longhorn-system, which Flux upgrades in place and Argo CD applies over: the chart names it
	// in Helm's annotation and in app.kubernetes.io/instance, which Argo CD's render keeps.
	let Foreign = [for d in Items
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		let Instance = [if L["app.kubernetes.io/instance"] != _|_ {L["app.kubernetes.io/instance"]}, ""][0]
		if d.metadata.namespace != context.namespace || (Release != context.release && Instance != context.release) {
			"DaemonSet \(d.metadata.namespace)/\(d.metadata.name)\([if Release != "" {" (Helm release \(Release))"}, if Instance != "" {" (instance \(Instance))"}, ""][0])"
		}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the DaemonSets here: \(R.err)"}
	}
	if R.err == _|_ if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs a Longhorn that the longhorn addon can't take over: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or uninstall it first"}
	}
}
