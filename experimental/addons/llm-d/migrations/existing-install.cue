import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Each CRD a pool needs, by name.
_reads: {
	for i, n in context.crds {
		"\(i)": kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}}
	}
}

// Every read has run.
if len([for _, r in _reads if r.$returns != _|_ {r}]) == len(context.crds) {
	let Found = [for i, n in context.crds let R = _reads["\(i)"].$returns if R.err == _|_ {{name: n, crd: R.value}}]
	let Missing = [for i, n in context.crds let R = _reads["\(i)"].$returns if R.err != _|_ if R.err =~ "not found" {n}]
	let Failed = [for i, n in context.crds let R = _reads["\(i)"].$returns if R.err != _|_ if R.err !~ "not found" {"\(n): \(R.err)"}]
	// A CRD this addon applied carries its label, and an earlier install's stays when the addon is disabled.
	let Foreign = [for f in Found
		let L = [if f.crd.metadata.labels != _|_ {f.crd.metadata.labels}, {}][0]
		let A = [if f.crd.metadata.annotations != _|_ {f.crd.metadata.annotations}, {}][0]
		if L["addons.oam.dev/llm-d"] == _|_ {
			let Owner = [
				if A["meta.helm.sh/release-name"] != _|_ {"Helm release \(A["meta.helm.sh/release-name"])\([if A["meta.helm.sh/release-namespace"] != _|_ {" (\(A["meta.helm.sh/release-namespace"]))"}, ""][0])"},
				if L["app.oam.dev/name"] != _|_ {"Application \(L["app.oam.dev/name"])"},
				"no addon: applied by hand or by another tool",
			][0]
			"\(f.name) belongs to \(Owner)"
		}]
	if len(Failed) > 0 {
		readFailed: builtin.#Fail & {$params: message: "can't read the CRDs here: \(Failed[0])"}
	}
	if len(Failed) == 0 if context.mode == "install" if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "\(strings.Join(Foreign, "; ")). Nothing was changed. Enable llm-d with crds=existing to use the CRDs already here, or remove them first"}
	}
	if len(Failed) == 0 if context.mode == "existing" if len(Missing) > 0 {
		missing: builtin.#Fail & {$params: message: "crds=existing, but this cluster has no \(strings.Join(Missing, ", ")). Nothing was changed. Install them, or enable llm-d with crds=install"}
	}
}
