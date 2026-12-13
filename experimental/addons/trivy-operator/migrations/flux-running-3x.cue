import "vela/kube"
import "vela/builtin"

parameter: {}

// helm-controller under the fluxcd addon's names: fluxcd-helm-controller from 3.x, which 3.1.2 depends on, and
// helm-controller from 4.0.0.
_reads: {
	for n in ["fluxcd-helm-controller", "helm-controller"] {
		(n): kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: n, namespace: "flux-system"}}}
	}
}

// $returns is filled only once the reads have run.
if len([for _, r in _reads if r.$returns != _|_ {r}]) == len(_reads) {
	_ready: len([for _, r in _reads if r.$returns.err == _|_ if r.$returns.value.status != _|_ if r.$returns.value.status.availableReplicas != _|_ if r.$returns.value.status.availableReplicas > 0 {r}]) > 0
	if !_ready {
		stop: builtin.#Fail & {$params: message: "3.1.2's release is Flux's to uninstall, and Flux's helm-controller isn't running in flux-system on this cluster. Enable the fluxcd addon again, or start helm-controller, and the upgrade carries on"}
	}
}
