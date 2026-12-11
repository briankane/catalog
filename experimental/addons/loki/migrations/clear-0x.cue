import "vela/kube"

parameter: {}

_objects: [
	{apiVersion: "apps/v1", kind: "Deployment"},
	{apiVersion: "v1", kind: "Service"},
	{apiVersion: "v1", kind: "ConfigMap"},
]

_reads: {
	for o in _objects {
		(o.kind): kube.#Read & {$params: value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: "loki", namespace: context.namespace}}}
	}
}

// Only 0.3.2's, so a retry after the chart made its own deletes nothing.
deletes: {
	for o in _objects {
		let R = _reads[o.kind]
		if R.$returns != _|_ if R.$returns.err == _|_ if R.$returns.value.metadata.labels != _|_ if R.$returns.value.metadata.labels["app.oam.dev/name"] != _|_ if R.$returns.value.metadata.labels["app.oam.dev/name"] == "addon-loki" {
			(o.kind): kube.#Delete & {$params: value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: "loki", namespace: context.namespace}}}
		}
	}
}
