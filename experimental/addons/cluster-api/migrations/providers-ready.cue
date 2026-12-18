import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Every provider the parameters turn on, as {kind, namespace, name}, in the order the addon lists them.
_reads: {
	for i, p in context.providers {
		"\(i)": kube.#Read & {$params: value: {apiVersion: "operator.cluster.x-k8s.io/v1alpha2", kind: p.kind, metadata: {name: p.name, namespace: p.namespace}}}
	}
}

// Every read has run.
if len([for _, r in _reads if r.$returns != _|_ {r}]) == len(context.providers) {
	let Waiting = [
		for i, p in context.providers
		let R = _reads["\(i)"].$returns
		let S = [if R.err == _|_ if R.value.status != _|_ {R.value.status}, {}][0]
		let Conds = [if S.conditions != _|_ for c in S.conditions {c}]
		// The operator says what holds a provider back on its conditions that aren't True.
		let Why = [for c in Conds if c.status == "False" if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"}]
		if R.err != _|_ || len([for c in Conds if c.type == "Ready" if c.status == "True" {c}]) == 0 {
			"\(p.kind) \(p.namespace)/\(p.name) (\([if R.err != _|_ {R.err}, if len(Why) > 0 {Why[0]}, "not reported yet"][0]))"
		},
	]
	if len(Waiting) > 0 {
		providers: builtin.#Fail & {$params: message: "\(len(Waiting)) of \(len(context.providers)) providers aren't ready yet, first \(Waiting[0]): waiting for them"}
	}
}
