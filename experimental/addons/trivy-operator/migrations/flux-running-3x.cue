import "vela/kube"
import "vela/builtin"

parameter: {}

_d: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "helm-controller", namespace: "flux-system"}}}

// $returns is filled only once the read has run.
if _d.$returns != _|_ {
	_ready: [if _d.$returns.err == _|_ if _d.$returns.value.status != _|_ if _d.$returns.value.status.availableReplicas != _|_ {_d.$returns.value.status.availableReplicas > 0}, false][0]
	if !_ready {
		stop: builtin.#Fail & {$params: message: "3.1.2's release is Flux's to uninstall, and Flux's helm-controller isn't running in flux-system on this cluster. Enable the fluxcd addon again, or start helm-controller, and the upgrade carries on"}
	}
}
