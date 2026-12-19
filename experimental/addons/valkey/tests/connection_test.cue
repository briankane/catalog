import "vela/test"

_conn: {
	definition: "valkey/v1alpha1/connection"
	crds: ["crds/valkey.yaml"]
	context: {name: "app", namespace: "shop"}
}

// _vk is a Valkey another Application made, as the operator reports it.
_vk: {
	_ns:    *"shop" | string
	_ready: *"True" | string
	_spec: {...}
	out: {
		apiVersion: "hyperspike.io/v1"
		kind:       "Valkey"
		metadata: {name: "cache", namespace: _ns}
		spec: {standalone: *true | bool, _spec}
		status: conditions: [{type: "Ready", status: _ready}]
	}
}

"how to reach a standalone Valkey, and the name of the Secret holding its password": test.#SourceExec & _conn & {
	parameter: name: "cache"
	resources: [_vk.out]
	expect: output: {
		name:      "cache"
		namespace: "shop"
		host:      "cache.shop.svc"
		port:      6379
		mode:      "standalone"
		secret:    "cache"
		tls:       false
		ready:     true
	} @exact()
}

"a cluster in another namespace, its password in a Secret of the user's, over TLS": test.#SourceExec & _conn & {
	parameter: {name: "cache", namespace: "valkey"}
	resources: [(_vk & {_ns: "valkey", _spec: {standalone: false, servicePassword: {name: "cache-password", key: "password"}, tls: true}}).out]
	expect: output: {namespace: "valkey", host: "cache.valkey.svc", mode: "cluster", secret: "cache-password", tls: true}
}

"no Secret for one that takes no password": test.#SourceExec & _conn & {
	parameter: name: "cache"
	resources: [(_vk & {_spec: anonymousAuth: true}).out]
	expect: output: secret: ""
}

"not ready until the operator says so": test.#SourceExec & _conn & {
	parameter: name: "cache"
	resources: [(_vk & {_ready: "False"}).out]
	expect: output: ready: false
}

"not ready before the operator reports anything": test.#SourceExec & _conn & {
	parameter: name: "cache"
	resources: [{apiVersion: "hyperspike.io/v1", kind: "Valkey", metadata: {name: "cache", namespace: "shop"}, spec: standalone: true}]
	expect: output: ready: false
}

"reads nothing but the Valkey": test.#SourceExec & _conn & {
	parameter: name: "cache"
	resources: [_vk.out]
	expect: calls: "vela/kube": "#Get": [{$params: resource: {apiVersion: "hyperspike.io/v1", kind: "Valkey", metadata: {name: "cache", namespace: "shop"}}}] @exact()
}

"fails on a Valkey that doesn't exist": test.#SourceExec & _conn & {
	parameter: name: "nope"
	expect: error: _
}
