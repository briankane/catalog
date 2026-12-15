import (
	"list"
	"vela/kube"
)

connection: {
	type:        "source"
	alias:       "NATS Connection"
	description: "How to reach the addon's NATS: its client URL, over TLS when the server serves it, its WebSocket and monitoring addresses, whether every server is ready, and with an account, the name of the Secret its credentials are in. Reads no credential: an app reads that from the Secret."
}

template: {
	schema: {
		name:              string
		namespace:         string
		url:               string
		websocketURL:      string
		monitorURL:        string
		monitorEndpoint:   string
		tls:               bool
		ready:             bool
		replicas:          int
		version:           string
		credentialsSecret: string
		credentialsKind:   string
	}

	// The addresses never change, and readiness is read again within the minute; a failed read keeps serving the last
	// good answer.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The namespace the addon runs NATS in. Default: nats
		// +ui:label=Namespace
		namespace: *"nats" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The NATS release's name. Default: nats
		// +ui:advanced
		// +ui:label=Name
		name: *"nats" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=An account component's name in the Application's namespace, whose Secret's name to give
		// +ui:label=Account
		account?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	}

	let N = parameter.name
	let NS = parameter.namespace
	// Sources read the hub: the controller's source reads don't route to other clusters.
	_sts: kube.#Get & {
		$params: resource: {
			apiVersion: "apps/v1"
			kind:       "StatefulSet"
			metadata: {name: N, namespace: NS}
		}
	}
	_svc: kube.#Get & {
		$params: resource: {
			apiVersion: "v1"
			kind:       "Service"
			metadata: {name: N, namespace: NS}
		}
	}
	_reads: {
		if parameter.account != _|_ {
			account: kube.#Get & {
				$params: resource: {
					apiVersion: "jetstream.nats.io/v1beta2"
					kind:       "Account"
					metadata: {name: parameter.account, namespace: context.namespace}
				}
			}
		}
	}

	_s: _sts.$returns
	_mounts: [for c in _s.spec.template.spec.containers if c.name == "nats" for m in *c.volumeMounts | [] {m.mountPath}]
	_tls: list.Contains(_mounts, "/etc/nats-certs/nats")
	_wsTLS: list.Contains(_mounts, "/etc/nats-certs/websocket")
	_ports: *_svc.$returns.spec.ports | []
	_port: [for p in _ports if p.name == "nats" {p.port}, 4222][0]
	_ws: [for p in _ports if p.name == "websocket" {p.port}]
	_want: *_s.spec.replicas | 1
	_a: *_reads.account.$returns.spec | {}
	_kinds: [for k in ["creds", "user", "token", "nkey"] if _a[k] != _|_ {k}]

	output: {
		name:      N
		namespace: NS
		url:       "\([if _tls {"tls"}, "nats"][0])://\(N).\(NS).svc:\(_port)"
		websocketURL: [for p in _ws {"\([if _wsTLS {"wss"}, "ws"][0])://\(N).\(NS).svc:\(p)"}, ""][0]
		monitorURL:      "http://\(N)-headless.\(NS).svc:8222"
		monitorEndpoint: "\(N)-headless.\(NS).svc:8222"
		tls:             _tls
		ready:           (*_s.status.readyReplicas | 0) == _want
		replicas:        _want
		version:         *_s.metadata.labels."app.kubernetes.io/version" | ""
		credentialsSecret: [for k in _kinds {_a[k].secret.name}, ""][0]
		credentialsKind: [for k in _kinds {k}, ""][0]
	}
}
