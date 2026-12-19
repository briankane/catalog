import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every Deployment, for a LeaderWorkerSet controller under any name: its image is lws/lws on any registry.
_deployments: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "Deployment"}}

if _deployments.$returns != _|_ {
	let R = _deployments.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	// The addon's own controller, and one a plain helm install of the lws release left in lws-system, which the shared
	// install takes over in place.
	let Foreign = [for d in Items
		let Images = [if d.spec.template.spec.containers != _|_ for c in d.spec.template.spec.containers {c.image}]
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
		let Ours = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"] == "addon-leaderworkerset"}, false][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		if len([for i in Images if i =~ "/lws/lws[:@]" {i}]) > 0
		if !Ours
		if d.metadata.namespace != context.controllerNamespace || Release != context.release {
			"Deployment \(d.metadata.namespace)/\(d.metadata.name)\([if Release != "" {" (Helm release \(Release))"}, ""][0])"
		}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(R.err)"}
	}
	if R.err == _|_ if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs a LeaderWorkerSet controller that the leaderworkerset addon can't take over: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first"}
	}
}
