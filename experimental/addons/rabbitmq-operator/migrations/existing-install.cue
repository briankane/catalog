import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let Own = "addon-rabbitmq-operator"

// Every Deployment, for an operator under any name or chart.
_deployments: kube.#List & {$params: resource: {apiVersion: "apps/v1", kind: "Deployment"}}

// 1.x's HelmRelease, at either version Flux serves it: a cluster without Flux has neither.
_releases: {
	for v in ["v2", "v2beta1"] {
		(v): kube.#List & {$params: {
			resource: {apiVersion: "helm.toolkit.fluxcd.io/\(v)", kind: "HelmRelease"}
			filter: matchingLabels: "app.oam.dev/name": Own
		}}
	}
}

// The cluster-wide objects upstream's manifests make under the names the addon uses.
_named: [
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: name: "rabbitmq-cluster-operator-role"},
	{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: name: "messaging-topology-manager-role"},
	{apiVersion: "admissionregistration.k8s.io/v1", kind: "ValidatingWebhookConfiguration", metadata: name: "cluster-operator-validating-webhook-configuration"},
	{apiVersion: "admissionregistration.k8s.io/v1", kind: "ValidatingWebhookConfiguration", metadata: name: "messaging-topology-validating-webhook-configuration"},
]
_reads: {for i, o in _named {"\(i)": kube.#Read & {$params: value: o}}}

#Ours: {
	o: {...}
	let L = [if o.metadata.labels != _|_ {o.metadata.labels}, {}][0]
	out: [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"] == Own}, false][0]
}

// Every read has run.
if _deployments.$returns != _|_ if len([for _, r in _releases if r.$returns != _|_ {r}]) == 2 if len([for _, r in _reads if r.$returns != _|_ {r}]) == len(_named) {
	let R = _deployments.$returns
	let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]

	// Where 1.x's HelmRelease lives: its Helm release, of the same name, made the old operators there.
	let Old = [for _, r in _releases if r.$returns.err == _|_ if r.$returns.values != _|_ if r.$returns.values.items != _|_ for h in r.$returns.values.items {h.metadata.namespace}]
	let Operators = [for d in Items
		let Images = [for c in d.spec.template.spec.containers {c.image}]
		let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
		let From1x = [if A["meta.helm.sh/release-name"] != _|_ if A["meta.helm.sh/release-namespace"] != _|_ {A["meta.helm.sh/release-name"] == "rabbitmq-operator" && len([for n in Old if n == A["meta.helm.sh/release-namespace"] {n}]) > 0}, false][0]
		if len([for i in Images if i =~ "(^|/)rabbitmq/(cluster-operator|messaging-topology-operator)[:@]|(^|/)(rabbitmq-cluster-operator|rmq-messaging-topology-operator)[:@]" {i}]) > 0
		if !(#Ours & {o: d}).out
		if !From1x {
			"Deployment \(d.metadata.namespace)/\(d.metadata.name)"
		}]
	let Absent = "not found"
	let Failed = [for i, o in _named let G = _reads["\(i)"].$returns if G.err != _|_ if G.err !~ Absent {"\(o.kind) \(o.metadata.name): \(G.err)"}]
	let Left = [for i, o in _named let G = _reads["\(i)"].$returns if G.err == _|_ if !(#Ours & {o: G.value}).out {"\(o.kind) \(o.metadata.name)"}]
	if R.err != _|_ {
		readFailed: builtin.#Fail & {$params: message: "can't list the Deployments here: \(R.err)"}
	}
	if R.err == _|_ if len(Failed) > 0 {
		readFailed: builtin.#Fail & {$params: message: "can't read what the RabbitMQ operators make here: \(Failed[0])"}
	}
	if R.err == _|_ if len(Failed) == 0 if len(Operators) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs a RabbitMQ operator that the rabbitmq-operator addon didn't install: \(strings.Join(Operators, ", ")). Nothing was changed. Enable the addon with installOperator=false to use it with the crate's definitions, or remove it first"}
	}
	if R.err == _|_ if len(Failed) == 0 if len(Operators) == 0 if len(Left) > 0 {
		leftover: builtin.#Fail & {$params: message: "this cluster holds the RabbitMQ operators' \(strings.Join(Left, ", ")), which the rabbitmq-operator addon didn't make: another install left them, or still uses them. Nothing was changed. Delete them first, or enable the addon with installOperator=false"}
	}
}
