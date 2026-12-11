import "vela/kube"

parameter: {}

// Only 0.4.4's, so a retry after the chart made its own deletes nothing.
_name: [if context.releaseName != _|_ {context.releaseName}, "grafana"][0]
_d: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: _name, namespace: context.namespace}}}

if _d.$returns != _|_ if _d.$returns.err == _|_ if _d.$returns.value.metadata.labels != _|_ if _d.$returns.value.metadata.labels["app.oam.dev/name"] != _|_ if _d.$returns.value.metadata.labels["app.oam.dev/name"] == "addon-grafana" {
	delete: kube.#Delete & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: _name, namespace: context.namespace}}}
}
