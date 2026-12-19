import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Each CRD a pool needs, with the version the router chart writes and, when the addon installed it, its release.
_reads: {
	for i, c in context.served {
		"\(i)": kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: c.name}}
	}
}

// Every read has run.
if len([for _, r in _reads if r.$returns != _|_ {r}]) == len(context.served) {
	let Waiting = [
		for i, c in context.served
		let R = _reads["\(i)"].$returns
		let Conditions = [if R.err == _|_ if R.value.status != _|_ if R.value.status.conditions != _|_ {R.value.status.conditions}, []][0]
		let Established = len([for x in Conditions if x.type == "Established" if x.status == "True" {x}]) > 0
		let Versions = [if R.err == _|_ {R.value.spec.versions}, []][0]
		let Serves = len([for v in Versions if v.name == c.version if v.served {v}]) > 0
		let A = [if R.err == _|_ if R.value.metadata.annotations != _|_ {R.value.metadata.annotations}, {}][0]
		let Bundle = [if c.bundle != _|_ if A[c.bundle.annotation] != _|_ {A[c.bundle.annotation]}, ""][0]
		let Why = [
			if R.err != _|_ {"\(c.name) isn't there: \(R.err)"},
			if !Established {"\(c.name) isn't established yet"},
			if !Serves {"\(c.name) doesn't serve \(c.version), which llm-d's router needs: its CRDs are from an older release"},
			if c.bundle != _|_ if Bundle != c.bundle.value {"\(c.name) is from release \([if Bundle != "" {Bundle}, "unknown"][0]), not \(c.bundle.value): check crdsURL serves the release's own manifests"},
		]
		if len(Why) > 0 {Why[0]},
	]
	if len(Waiting) > 0 {
		crds: builtin.#Fail & {$params: message: "\(len(Waiting)) of \(len(context.served)) CRDs aren't ready, first \(Waiting[0]): waiting for them"}
	}
}
