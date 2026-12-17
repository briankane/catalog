import "vela/kube"

parameter: {}

_objects: [
	{apiVersion: "apps/v1", kind: "DaemonSet"},
	{apiVersion: "v1", kind: "Service"},
]

_reads: {
	for o in _objects {
		(o.kind): kube.#Read & {$params: value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: "node-exporter", namespace: context.namespace}}}
	}
}

// Only 0.3.0's: the chart's carry Helm's chart label, so a retry after the chart made its own deletes nothing.
deletes: {
	for o in _objects {
		let R = _reads[o.kind]
		if R.$returns != _|_ if R.$returns.err == _|_ {
			let L = [if R.$returns.value.metadata.labels != _|_ {R.$returns.value.metadata.labels}, {}][0]
			if L["helm.sh/chart"] == _|_ if L["app.oam.dev/name"] != _|_ if L["app.oam.dev/name"] == "addon-node-exporter" {
				(o.kind): kube.#Delete & {$params: value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: "node-exporter", namespace: context.namespace}}}
			}
		}
	}
}
