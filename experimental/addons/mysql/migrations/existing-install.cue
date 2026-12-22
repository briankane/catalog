import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every Deployment, for an operator under any name: Percona's bundle.yaml and its chart name it differently.
_deployments: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "Deployment"}}

if _deployments.$returns != _|_ {
	let R = _deployments.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	// The addon's own operator, and the release in its namespace the shared install takes over in place.
	let Foreign = [for d in Items
		let Images = [for c in d.spec.template.spec.containers {c.image}]
		if d.metadata.name == "percona-server-mysql-operator" || len([for i in Images if i =~ "(^|/)percona-server-mysql-operator[:@]" {i}]) > 0
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
		let Ours = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"] == "addon-mysql"}, false][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		if !Ours
		if d.metadata.namespace != context.namespace || Release != context.release {
			"Deployment \(d.metadata.namespace)/\(d.metadata.name)\([if Release != "" {" (Helm release \(Release))"}, ""][0])"
		}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(R.err)"}
	}
	if R.err == _|_ if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs the Percona Operator for MySQL in a way the mysql addon can't take over: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first"}
	}
}
