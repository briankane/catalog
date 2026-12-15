import "vela/test"

_conn: {
	definition: "nats/v1alpha1/connection"
	crds: ["crds/accounts.yaml"]
	context: {name: "nats", namespace: "shop"}
}

// _server is the nats chart's StatefulSet and Service, as Kubernetes reports them.
_server: {
	_ns:        *"nats" | string
	_replicas:  *1 | int
	_ready:     *1 | int
	_tls:       *false | bool
	_websocket: *false | bool
	sts: {
		apiVersion: "apps/v1"
		kind:       "StatefulSet"
		metadata: {name: "nats", namespace: _ns, labels: "app.kubernetes.io/version": "2.15.3"}
		spec: {
			replicas:    _replicas
			serviceName: "nats-headless"
			selector: matchLabels: app: "nats"
			template: {
				metadata: labels: app: "nats"
				spec: containers: [{
					name:  "nats"
					image: "nats:2.15.3-alpine"
					volumeMounts: [
						{name: "config", mountPath: "/etc/nats-config"},
						if _tls {name: "nats-tls", mountPath: "/etc/nats-certs/nats"},
					]
				}]
			}
		}
		status: {replicas: _replicas, readyReplicas: _ready, availableReplicas: _ready}
	}
	svc: {
		apiVersion: "v1"
		kind:       "Service"
		metadata: {name: "nats", namespace: _ns}
		spec: {
			selector: app: "nats"
			ports: [
				{name: "nats", port: 4222, targetPort: "nats"},
				if _websocket {name: "websocket", port: 8080, targetPort: "websocket"},
			]
		}
	}
	out: [sts, svc]
}

_account: {
	_spec: *{creds: {secret: name: "shop-nats-creds", file: "nats.creds"}} | {...}
	apiVersion: "jetstream.nats.io/v1beta2"
	kind:       "Account"
	metadata: {name: "shop-nats", namespace: "shop"}
	spec: _spec
}

"the addon's server, from the Application's namespace": test.#SourceExec & _conn & {
	parameter: {}
	resources: _server.out
	expect: {
		output: {
			name:              "nats"
			namespace:         "nats"
			url:               "nats://nats.nats.svc:4222"
			websocketURL:      ""
			monitorURL:        "http://nats-headless.nats.svc:8222"
			monitorEndpoint:   "nats-headless.nats.svc:8222"
			tls:               false
			ready:             true
			replicas:          1
			version:           "2.15.3"
			credentialsSecret: ""
			credentialsKind:   ""
		} @exact()
		calls: "vela/kube": "#Get": [
			{$params: resource: {kind: "StatefulSet", metadata: {name: "nats", namespace: "nats"}}},
			{$params: resource: {kind: "Service", metadata: {name: "nats", namespace: "nats"}}},
		] @contains()
	}
}

"a server with TLS is reached on tls://": test.#SourceExec & _conn & {
	parameter: {}
	resources: (_server & {_tls: true}).out
	expect: output: {url: "tls://nats.nats.svc:4222", tls: true}
}

"websocket gives its URL": test.#SourceExec & _conn & {
	parameter: {}
	resources: (_server & {_websocket: true}).out
	expect: output: websocketURL: "ws://nats.nats.svc:8080"
}

"not ready until every server is": test.#SourceExec & _conn & {
	parameter: {}
	resources: (_server & {_replicas: 3, _ready: 2}).out
	expect: output: {ready: false, replicas: 3}
}

"a server in another namespace, under another name": test.#SourceExec & _conn & {
	parameter: {namespace: "messaging", name: "bus"}
	resources: [
		(_server & {_ns: "messaging"}).sts & {metadata: name: "bus"},
		(_server & {_ns: "messaging"}).svc & {metadata: name: "bus"},
	]
	expect: output: {
		url:        "nats://bus.messaging.svc:4222"
		monitorURL: "http://bus-headless.messaging.svc:8222"
	}
}

"an account hands back the name of its Secret, never what is in it": test.#SourceExec & _conn & {
	parameter: account: "shop-nats"
	resources: [for r in _server.out {r}, _account]
	expect: output: {credentialsSecret: "shop-nats-creds", credentialsKind: "creds"}
}

"an account on a user and password": test.#SourceExec & _conn & {
	parameter: account: "shop-nats"
	resources: [for r in _server.out {r}, _account & {_spec: user: {secret: name: "shop-nats-user", user: "username", password: "password"}}]
	expect: output: {credentialsSecret: "shop-nats-user", credentialsKind: "user"}
}

"an account with no credentials": test.#SourceExec & _conn & {
	parameter: account: "shop-nats"
	resources: [for r in _server.out {r}, _account & {_spec: servers: ["nats://a:4222"]}]
	expect: output: {credentialsSecret: "", credentialsKind: ""}
}

"a server that isn't there is an error naming it": test.#SourceExec & _conn & {
	parameter: {}
	resources: []
	expect: error: =~"nats"
}
