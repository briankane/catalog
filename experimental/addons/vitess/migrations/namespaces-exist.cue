import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_reads: {for i, n in context.namespaces {"\(i)": kube.#Read & {$params: value: {apiVersion: "v1", kind: "Namespace", metadata: name: n}}}}

if len([for _, r in _reads if r.$returns != _|_ {r}]) == len(context.namespaces) {
	let Missing = [for i, n in context.namespaces let G = _reads["\(i)"].$returns if G.err != _|_ if G.err =~ "not found" {n}]
	let Failed = [for i, n in context.namespaces let G = _reads["\(i)"].$returns if G.err != _|_ if G.err !~ "not found" {"\(n): \(G.err)"}]
	if len(Failed) > 0 {
		readFailed: builtin.#Fail & {$params: message: "can't read the namespaces in namespaces here: \(Failed[0])"}
	}
	if len(Failed) == 0 if len(Missing) > 0 {
		missing: builtin.#Fail & {$params: message: "namespaces lists \(strings.Join(Missing, ", ")), which doesn't exist on this cluster. Nothing was changed. Create it first, or take it out of namespaces"}
	}
}
