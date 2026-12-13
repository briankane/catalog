import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// Flux keeps a HelmRelease, behind its finalizer, until it has uninstalled the release, so the HelmRelease gone means
// the release is.
_reads: {
	for v in ["v2", "v2beta2", "v2beta1"] {
		(v): kube.#Read & {$params: value: {
			apiVersion: "helm.toolkit.fluxcd.io/\(v)"
			kind:       "HelmRelease"
			metadata: {name: "aqua-trivy-system-helm", namespace: context.namespace}
		}}
	}
}
_read: [for _, r in _reads if r.$returns != _|_ {r}]
_found: [for v, r in _reads if r.$returns != _|_ if r.$returns.err == _|_ {{version: v, value: r.$returns.value}}]

if len(_read) == len(_reads) if len(_found) > 0 {
	let H = _found[0]
	if H.value.metadata.deletionTimestamp == _|_ {
		delete: kube.#Delete & {$params: value: {
			apiVersion: "helm.toolkit.fluxcd.io/\(H.version)"
			kind:       "HelmRelease"
			metadata: {name: "aqua-trivy-system-helm", namespace: context.namespace}
		}}
	}
	wait: builtin.#ConditionalWait & {$params: {
		continue: false
		message:  "waiting for Flux to uninstall 3.1.2's release \(context.namespace)-aqua-trivy-system-helm"
	}}
}
