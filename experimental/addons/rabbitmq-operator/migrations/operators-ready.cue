import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.namespace

let Operators = [
	{deployment: "rabbitmq-cluster-operator", lease: "rabbitmq-cluster-operator-leader-election", certificate: "cluster-operator-serving-cert", webhooks: ["cluster-operator-mutating-webhook-configuration", "cluster-operator-validating-webhook-configuration"]},
	{deployment: "messaging-topology-operator", lease: "messaging-topology-operator-leader-election", certificate: "messaging-topology-serving-cert", webhooks: ["messaging-topology-mutating-webhook-configuration", "messaging-topology-validating-webhook-configuration"]},
]

_deployments: {for o in Operators {(o.deployment): kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: o.deployment, namespace: NS}}}}}
_leases: {for o in Operators {(o.lease): kube.#Read & {$params: value: {apiVersion: "coordination.k8s.io/v1", kind: "Lease", metadata: {name: o.lease, namespace: NS}}}}}
_certificates: {for o in Operators {(o.certificate): kube.#Read & {$params: value: {apiVersion: "cert-manager.io/v1", kind: "Certificate", metadata: {name: o.certificate, namespace: NS}}}}}
_webhooks: {
	for o in Operators for w in o.webhooks {
		(w): kube.#Read & {$params: value: {
			apiVersion: "admissionregistration.k8s.io/v1"
			kind: [if strings.Contains(w, "mutating") {"MutatingWebhookConfiguration"}, "ValidatingWebhookConfiguration"][0]
			metadata: name: w
		}}
	}
}
_pods: kube.#List & {$params: {
	resource: {apiVersion: "v1", kind: "Pod"}
	filter: namespace: NS
}}
_crds: {for i, n in context.crds {"\(i)": kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}}}}

if len([for _, r in _deployments if r.$returns != _|_ {r}]) == len(Operators) if len([for _, r in _leases if r.$returns != _|_ {r}]) == len(Operators) if len([for _, r in _certificates if r.$returns != _|_ {r}]) == len(Operators) if len([for _, r in _webhooks if r.$returns != _|_ {r}]) == 4 if _pods.$returns != _|_ if len([for _, r in _crds if r.$returns != _|_ {r}]) == len(context.crds) {
	let Pending = [for i, n in context.crds let G = _crds["\(i)"].$returns
		let Conds = [if G.err == _|_ if G.value.status != _|_ if G.value.status.conditions != _|_ for c in G.value.status.conditions {c}]
		if len([for c in Conds if c.type == "Established" if c.status == "True" {c}]) == 0 {n}]
	let Pods = [if _pods.$returns.err == _|_ if _pods.$returns.values != _|_ if _pods.$returns.values.items != _|_ for p in _pods.$returns.values.items {p}]

	// Each group of reasons in order: the CRDs, cert-manager's certificates and CA, then the operators.
	let Groups = [
		[if len(Pending) > 0 {"CRD \(strings.Join(Pending, ", ")) isn't established yet"}],
		for o in Operators {
			let C = _certificates[o.certificate].$returns
			let Conds = [if C.err == _|_ if C.value.status != _|_ if C.value.status.conditions != _|_ for c in C.value.status.conditions {c}]
			let Ready = len([for c in Conds if c.type == "Ready" if c.status == "True" {c}]) > 0
			let Note = [for c in Conds if c.type == "Ready" if c.message != _|_ {": \(c.message)"}, ""][0]
			[
				if C.err != _|_ {"no Certificate \(NS)/\(o.certificate) yet (\(C.err)): the operators need cert-manager, and its webhook, running"},
				if !Ready {"cert-manager hasn't issued \(o.deployment)'s webhook certificate \(NS)/\(o.certificate) yet\(Note)"},
			]
		},
		for o in Operators for w in o.webhooks {
			let W = _webhooks[w].$returns
			let Bundles = [if W.err == _|_ if W.value.webhooks != _|_ for h in W.value.webhooks if h.clientConfig.caBundle != _|_ if h.clientConfig.caBundle != "" {h}]
			let All = [if W.err == _|_ if W.value.webhooks != _|_ for h in W.value.webhooks {h}]
			[
				if W.err != _|_ {"no webhook configuration \(w) yet: \(W.err)"},
				if len(Bundles) < len(All) {"cert-manager's CA injector hasn't put a CA into \(w) yet"},
			]
		},
		for o in Operators {
			let D = _deployments[o.deployment].$returns
			let Want = [if D.err == _|_ if D.value.spec.replicas != _|_ {D.value.spec.replicas}, 1][0]
			let Ready = [if D.err == _|_ if D.value.status != _|_ if D.value.status.readyReplicas != _|_ {D.value.status.readyReplicas}, 0][0]
			let Waits = [for p in Pods if strings.HasPrefix(p.metadata.name, o.deployment+"-") if p.status.containerStatuses != _|_ for c in p.status.containerStatuses if c.state.waiting != _|_ {
				"pod \(p.metadata.name) \([if c.state.waiting.reason != _|_ {c.state.waiting.reason}, "waiting"][0])"
			}]
			[
				if D.err != _|_ {"no Deployment \(NS)/\(o.deployment) yet: \(D.err)"},
				if Ready < Want && len(Waits) > 0 {"\(o.deployment) \(Ready) of \(Want) ready, \(Waits[0])"},
				if Ready < Want {"\(o.deployment) \(Ready) of \(Want) ready"},
				if _leases[o.lease].$returns.err != _|_ {"\(o.deployment) hasn't taken its leader lease \(NS)/\(o.lease) yet"},
			]
		},
	]
	let Why = [for g in Groups for w in g {w}]
	if len(Why) > 0 {
		operators: builtin.#Fail & {$params: message: "the RabbitMQ operators aren't running yet: \(Why[0]): waiting for them"}
	}
}
