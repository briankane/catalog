import "vela/kube"

parameter: {}

// Only while it is still vela-prism's, made for 0.4.4's Config, never one the addon copied or generated.
_s: kube.#Read & {$params: value: {apiVersion: "v1", kind: "Secret", metadata: {name: "grafana.grafana-vela", namespace: context.namespace}}}

if _s.$returns != _|_ if _s.$returns.err == _|_ if _s.$returns.value.metadata.annotations != _|_ if _s.$returns.value.metadata.annotations["o11y.oam.dev/grafana-endpoint"] != _|_ {
	if _s.$returns.value.metadata.labels == _|_ || _s.$returns.value.metadata.labels["addons.oam.dev/copied-from"] == _|_ {
		delete: kube.#Delete & {$params: value: {apiVersion: "v1", kind: "Secret", metadata: {name: "grafana.grafana-vela", namespace: context.namespace}}}
	}
}
