import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let Own = "addon-vitess"

// Every Deployment, for an operator under any name: upstream's manifests label nothing but its pods.
_deployments: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "Deployment"}}

// The cluster-wide objects upstream's manifests make under the names the addon uses.
_named: [
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: name: "vitess-operator"},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", metadata: name: "vitess-operator"},
	{apiVersion: "scheduling.k8s.io/v1", kind: "PriorityClass", metadata: name: "vitess"},
	{apiVersion: "scheduling.k8s.io/v1", kind: "PriorityClass", metadata: name: "vitess-operator-control-plane"},
]
_reads: {for i, o in _named {"\(i)": kube.#Read & {$params: value: o}}}

#Ours: {
	o: {...}
	let L = [if o.metadata.labels != _|_ {o.metadata.labels}, {}][0]
	out: [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"] == Own}, false][0]
}

// Every read has run.
if _deployments.$returns != _|_ if len([for _, r in _reads if r.$returns != _|_ {r}]) == len(_named) {
	let R = _deployments.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
	let Operators = [for d in Items
		let Images = [for c in d.spec.template.spec.containers {c.image}]
		if d.metadata.name == "vitess-operator" || len([for i in Images if i =~ "(^|/)vitess-operator[:@]" {i}]) > 0
		if !(#Ours & {o: d}).out {
			"Deployment \(d.metadata.namespace)/\(d.metadata.name)"
		}]
	let Absent = "not found"
	let Failed = [for i, o in _named let G = _reads["\(i)"].$returns if G.err != _|_ if G.err !~ Absent {"\(o.kind) \(o.metadata.name): \(G.err)"}]
	let Left = [for i, o in _named let G = _reads["\(i)"].$returns if G.err == _|_ if !(#Ours & {o: G.value}).out {"\(o.kind) \(o.metadata.name)"}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(R.err)"}
	}
	if R.err == _|_ if len(Failed) > 0 {
		readFailed: builtin.#Fail & {$params: message: "can't read what vitess-operator makes here: \(Failed[0])"}
	}
	if R.err == _|_ if len(Failed) == 0 if len(Operators) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs vitess-operator that the vitess addon didn't install: \(strings.Join(Operators, ", ")). Nothing was changed. Enable the addon with installOperator=false to use it with the crate's definitions, or remove it first"}
	}
	if R.err == _|_ if len(Failed) == 0 if len(Operators) == 0 if len(Left) > 0 {
		leftover: builtin.#Fail & {$params: message: "this cluster holds vitess-operator's \(strings.Join(Left, ", ")), which the vitess addon didn't make: another install left them, or still uses them. Nothing was changed. Delete them first, or enable the addon with installOperator=false"}
	}
}
