import "vela/kube"

parameter: {}

retire: kube.#Delete & {$params: value: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease", metadata: {name: "gadget", namespace: context.namespace}}}
