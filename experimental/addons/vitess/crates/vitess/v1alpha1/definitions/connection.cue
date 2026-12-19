import (
	"strings"
	"vela/kube"
)

connection: {
	type:        "source"
	alias:       "Vitess Connection"
	description: "How to reach a Vitess cluster another component or Application runs: the host and port of its stable vtgate Service, its keyspaces, the name of the Secret holding its users, whether it serves TLS and whether it is ready. Reads no password: an app reads its own from a Secret."
}

template: {
	schema: {
		name:      string
		namespace: string
		host:      string
		port:      int
		keyspaces: [...string]
		usersSecret: string
		tls:         bool
		tlsSecret:   string
		version:     string
		ready:       bool
	}

	// A cluster's host and Secret names never change, and readiness is read again within the minute; a failed read
	// keeps serving the last good answer.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The Vitess cluster: the cluster component that made it
		// +ui:label=Cluster
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Its namespace. Default: the Application's
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}

	_ns: *parameter.namespace | context.namespace
	_get: kube.#Get & {
		// Sources read the hub: the controller's source reads don't route to other clusters.
		$params: resource: {
			apiVersion: "planetscale.com/v2"
			kind:       "VitessCluster"
			metadata: {name: parameter.name, namespace: _ns}
		}
	}
	_spec: *_get.$returns.spec | {}
	_s: *_get.$returns.status | {}
	_cells: *_spec.cells | []
	_gw: [if len(_cells) > 0 if _cells[0].gateway != _|_ {_cells[0].gateway}, {}][0]
	_ks: *_s.keyspaces | {}
	_want: [for k in *_spec.keyspaces | [] {k.name}]
	_tlsSecret: [if _gw.secureTransport != _|_ if _gw.secureTransport.tls != _|_ {_gw.secureTransport.tls.certSecret.name}, ""][0]
	_image: *_spec.images.vtgate | ""

	output: {
		name:      parameter.name
		namespace: _ns
		host:      "\(parameter.name).\(_ns).svc"
		port:      3306
		keyspaces: _want
		usersSecret: [if _gw.authentication != _|_ if _gw.authentication.static != _|_ {_gw.authentication.static.secret.name}, ""][0]
		tls:       _tlsSecret != ""
		tlsSecret: _tlsSecret
		// The Vitess major, from vtgate's image tag.
		version: [if _image =~ ":v[0-9]+" {strings.Split(strings.Split(_image, ":v")[1], ".")[0]}, ""][0]
		ready: len(_cells) > 0 && len([for k, c in *_s.cells | {} if (*c.gatewayAvailable | "") != "True" {k}]) == 0 && len([for n in _want if _ks[n] == _|_ || (*_ks[n].readyShards | 0) < (*_ks[n].desiredShards | 1) {n}]) == 0
	}
}
