import "vela/kube"

parameter: {}

_read: kube.#Read & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease", metadata: {name: "gadget", namespace: context.namespace}}}

if _read.$returns != _|_ if _read.$returns.err == _|_ {
	version: "1.0.0"
}
