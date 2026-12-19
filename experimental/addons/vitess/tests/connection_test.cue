import "vela/test"

_conn: {
	definition: "vitess/v1alpha1/connection"
	crds: ["crds/vitess.yaml"]
	context: {name: "db", namespace: "shop"}
}

// _vc is a cluster another Application made, as the operator reports it.
_vc: {
	_ns:    *"shop" | string
	_ready: *"True" | string
	_tls:   *false | bool
	out: {
		apiVersion: "planetscale.com/v2"
		kind:       "VitessCluster"
		metadata: {name: "orders", namespace: _ns}
		spec: {
			images: vtgate: "vitess/lite:v24.0.6"
			cells: [{name: "zone1", gateway: {
				authentication: static: secret: {name: "orders-users", key: "users.json"}
				if _tls {secureTransport: tls: {certSecret: {name: "orders-vtgate-tls", key: "tls.crt"}, keySecret: {name: "orders-vtgate-tls", key: "tls.key"}}}
			}}]
			keyspaces: [{name: "commerce"}, {name: "customer"}]
		}
		status: {
			cells: zone1: gatewayAvailable: _ready
			keyspaces: {
				commerce: {desiredShards: 1, readyShards: 1}
				customer: {desiredShards: 2, readyShards: 2}
			}
		}
	}
}

"how to reach a cluster, and the name of its users Secret": test.#SourceExec & _conn & {
	parameter: name: "orders"
	resources: [_vc.out]
	expect: {
		output: {
			name:        "orders"
			namespace:   "shop"
			host:        "orders.shop.svc"
			port:        3306
			keyspaces:   ["commerce", "customer"]
			usersSecret: "orders-users"
			tls:         false
			tlsSecret:   ""
			version:     "24"
			ready:       true
		} @exact()
		calls: "vela/kube": "#Get": [{$params: resource: {kind: "VitessCluster", metadata: {name: "orders", namespace: "shop"}}}]
	}
}

"a cluster in another namespace, serving TLS": test.#SourceExec & _conn & {
	parameter: {name: "orders", namespace: "data"}
	resources: [(_vc & {_ns: "data", _tls: true}).out]
	expect: output: {namespace: "data", host: "orders.data.svc", tls: true, tlsSecret: "orders-vtgate-tls"}
}

"not ready while vtgate is down": test.#SourceExec & _conn & {
	parameter: name: "orders"
	resources: [(_vc & {_ready: "False"}).out]
	expect: output: ready: false
}

"carries no password": test.#SourceExec & _conn & {
	parameter: name: "orders"
	resources: [_vc.out]
	expect: output: {password?: _|_, users?: _|_}
}

"fails on a cluster that doesn't exist": test.#SourceExec & _conn & {
	parameter: name: "nope"
	expect: error: _
}
