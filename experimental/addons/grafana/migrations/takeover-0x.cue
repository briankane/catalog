import "vela/kube"

parameter: {}

_name: [if context.releaseName != _|_ {context.releaseName}, "grafana"][0]

stamp: {
	for kind in ["Service", "ServiceAccount"] {
		(kind): kube.#Patch & {$params: {
			value: {apiVersion: "v1", "kind": kind, metadata: {name: _name, namespace: context.namespace}}
			patch: metadata: {
				labels: "app.kubernetes.io/managed-by": "Helm"
				annotations: {
					"meta.helm.sh/release-name":      _name
					"meta.helm.sh/release-namespace": context.namespace
				}
			}
		}}
	}
}
