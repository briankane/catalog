import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every Deployment, for an operator under any name: each release names it after itself.
_deployments: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "Deployment"}}

if _deployments.$returns != _|_ {
	let R = _deployments.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	// The addon's own operator, the 0.0.x addon's among them, and the release the shared install takes over in place.
	let Foreign = [for d in Items
		let Images = [for c in d.spec.template.spec.containers {c.image}]
		if d.metadata.name =~ "cloudtty-controller-manager$" || len([for i in Images if i =~ "(^|/)cloudshell-operator[:@]" {i}]) > 0
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
		let App = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"]}, ""][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		let Here = d.metadata.namespace == context.namespace && d.metadata.name == context.deployment
		if !(Here && (App == "addon-cloudshell" || (App == "" && Release == context.release))) {
			"Deployment \(d.metadata.namespace)/\(d.metadata.name)\([
				if App != "" {" (Application \(App))"},
				if Release != "" {" (Helm release \(Release))"},
				"",
			][0])"
		}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(R.err)"}
	}
	if R.err == _|_ if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs a cloudtty operator that the cloudshell addon can't take over: \(strings.Join(Foreign, ", ")). Nothing was changed. Remove it first, or set releaseName to the Helm release in vela-system to take it over"}
	}
}
