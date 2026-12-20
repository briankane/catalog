import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_deployments: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "Deployment"}}

if _deployments.$returns != _|_ {
	let R = _deployments.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	// A Karmada operator, by its image, or a control plane's controller manager, by its name. The addon's own operator,
	// one a plain helm install of the karmada-operator release left in its namespace (which the shared install takes
	// over in place), and the control plane the operator made for the addon's Karmada resource, by its labels, are not foreign.
	let Foreign = [for d in Items
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
		let Images = [for c in d.spec.template.spec.containers {c.image}]
		let Operator = len([for i in Images if i =~ "karmada/karmada-operator:" {i}]) > 0
		let ControlPlane = len([for i in Images if i =~ "karmada/karmada-controller-manager:" {i}]) > 0
		let OwnOperator = d.metadata.namespace == context.namespace && Release == "karmada-operator"
		let OwnControlPlane = d.metadata.namespace == context.namespace && (*L["app.kubernetes.io/managed-by"] | "") == "karmada-operator" && (*L["app.kubernetes.io/instance"] | "") == context.controlPlane
		if (Operator && !OwnOperator) || (ControlPlane && !OwnControlPlane) {
			"Deployment \(d.metadata.namespace)/\(d.metadata.name)\([if Release != "" {" (Helm release \(Release))"}, ""][0])"
		}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(R.err)"}
	}
	if R.err == _|_ if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs Karmada that the karmada addon can't take over: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use the crate's definitions with it, or remove it first"}
	}
}
