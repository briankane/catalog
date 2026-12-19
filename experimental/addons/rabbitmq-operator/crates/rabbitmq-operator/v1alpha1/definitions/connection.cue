import (
	"strings"
	"vela/kube"
)

connection: {
	type:        "source"
	alias:       "RabbitMQ Connection"
	description: "How to reach a RabbitMQ cluster another component or Application runs: its Service's host, its AMQP and HTTP ports, whether it serves TLS, its CA Secret, its RabbitMQ version, whether it is ready, and the name of its default user's Secret. Reads no password: an app reads its own from its user's Secret."
}

template: {
	schema: {
		name:            string
		namespace:       string
		host:            string
		amqpPort:        int
		managementPort:  int
		tls:             bool
		caSecret:        string
		version:         string
		ready:           bool
		adminSecret:     string
	}

	// A cluster's host and Secret names never change, and readiness is read again within the minute; a failed read
	// keeps serving the last good answer.
	storage: {
		storageTTL:     "1m"
		onStaleFailure: "use-stale"
	}

	parameter: {
		// +usage=The RabbitMQ cluster: the cluster component that made it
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
			apiVersion: "rabbitmq.com/v1beta1"
			kind:       "RabbitmqCluster"
			metadata: {name: parameter.name, namespace: _ns}
		}
	}
	_spec: *_get.$returns.spec | {}
	_s: *_get.$returns.status | {}
	_tls: *_spec.tls | {}
	_secure: (*_tls.secretName | "") != ""
	_only: _secure && (*_tls.disableNonTLSListeners | false)
	_parts: strings.Split(strings.Split(*_spec.image | "", "@")[0], "/")
	_last: _parts[len(_parts)-1]
	_true: [for c in *_s.conditions | [] if c.status == "True" {c.type}]

	output: {
		name:           parameter.name
		namespace:      _ns
		host:           "\(parameter.name).\(_ns).svc"
		amqpPort:       [if _only {5671}, 5672][0]
		managementPort: [if _only {15671}, 15672][0]
		tls:            _secure
		caSecret:       *_tls.caSecretName | ""
		version:        [if _last =~ ":[0-9]+[.][0-9]+" {strings.Split(strings.Split(_last, ":")[1], "-")[0]}, ""][0]
		ready:          len([for t in ["AllReplicasReady", "ClusterAvailable"] if len([for x in _true if x == t {x}]) == 0 {t}]) == 0
		adminSecret:    "\(parameter.name)-default-user"
	}
}
