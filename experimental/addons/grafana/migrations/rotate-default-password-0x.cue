import "vela/kube"

parameter: {}

// The admin Secret is the one 0.4.4's Deployment read its password from.
_name: [if context.releaseName != _|_ {context.releaseName}, "grafana"][0]
_d: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: _name, namespace: context.namespace}}}
_refs: [
	if _d.$returns != _|_ if _d.$returns.err == _|_ for c in _d.$returns.value.spec.template.spec.containers if c.env != _|_ for e in c.env if e.name == "GF_SECURITY_ADMIN_PASSWORD" if e.valueFrom.secretKeyRef != _|_ {e.valueFrom.secretKeyRef},
]

if len(_refs) > 0 {
	_s: kube.#Read & {$params: value: {apiVersion: "v1", kind: "Secret", metadata: {name: _refs[0].name, namespace: context.namespace}}}
	// kubevela, base64.
	if _s.$returns != _|_ if _s.$returns.err == _|_ if _s.$returns.value.data != _|_ if _s.$returns.value.data[_refs[0].key] != _|_ if _s.$returns.value.data[_refs[0].key] == "a3ViZXZlbGE=" {
		delete: kube.#Delete & {$params: value: {apiVersion: "v1", kind: "Secret", metadata: {name: _refs[0].name, namespace: context.namespace}}}
	}
}
