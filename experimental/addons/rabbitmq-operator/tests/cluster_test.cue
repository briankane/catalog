import "vela/test"

_bare: {
	definition: "rabbitmq-operator/v1alpha1/cluster"
	context: {name: "events", appName: "broker", namespace: "rabbitmq", appNamespace: "rabbitmq"}
}
_c: _bare & {parameter: version: *"4.4" | string}

_pods: {"app.kubernetes.io/name": "events", "app.kubernetes.io/component": "rabbitmq"}

// --- the RabbitmqCluster ---

"renders a cluster on RabbitMQ 4.4.2 with every feature flag enabled, 10Gi, protected from deletion": test.#ComponentRender & _c & {
	expect: output: {
		apiVersion: "rabbitmq.com/v1beta1"
		kind:       "RabbitmqCluster"
		metadata: {
			name: "events"
			labels: "rabbitmq.oam.dev/deletion-protection": "true"
			annotations: {} @exact()
		}
		spec: {
			image:                     "rabbitmq:4.4.2-management"
			replicas:                  1
			autoEnableAllFeatureFlags: true
			persistence: {storage: "10Gi"} @exact()
			service: {type: "ClusterIP"} @exact()
		} @exact()
	}
}

"version is required, so an addon upgrade never moves a cluster's RabbitMQ": test.#ComponentRender & _bare & {
	expect: error: =~"version"
}

"4.3 pins 4.3.9": test.#ComponentRender & _c & {
	parameter: version: "4.3"
	expect: output: spec: image: "rabbitmq:4.3.9-management"
}

"refuses a series the crate doesn't carry": test.#ComponentRender & _c & {
	parameter: version: "3.13"
	expect: error: =~"version"
}

"imageRegistry swaps Docker Hub for a mirror": test.#ComponentRender & _c & {
	parameter: imageRegistry: "registry.example.com/mirror/"
	expect: output: spec: image: "registry.example.com/mirror/rabbitmq:4.4.2-management"
}

"3 replicas, a storage class and resources": test.#ComponentRender & _c & {
	parameter: {replicas: 3, storage: {size: "50Gi", class: "fast"}, resources: {requests: {cpu: "500m", memory: "2Gi"}, limits: memory: "2Gi"}}
	expect: output: spec: {
		replicas: 3
		persistence: {storage: "50Gi", storageClassName: "fast"} @exact()
		resources: {requests: {cpu: "500m", memory: "2Gi"}, limits: memory: "2Gi"} @exact()
	}
}

"refuses an even replicas count, which quorum queues gain nothing from": test.#ComponentRender & _c & {
	parameter: replicas: 2
	expect: error: =~"replicas is 2: quorum queues need a majority.*Use 3, or set allowEvenReplicas"
}

"allowEvenReplicas lets an even count through": test.#ComponentRender & _c & {
	parameter: {replicas: 4, allowEvenReplicas: true}
	expect: output: spec: replicas: 4
}

"0 replicas is allowed, for a cluster scaled to nothing": test.#ComponentRender & _c & {
	parameter: replicas: 0
	expect: output: spec: replicas: 0
}

"deletionProtection off sets the label false, so the addon's policy lets the delete through": test.#ComponentRender & _c & {
	parameter: deletionProtection: false
	expect: output: metadata: labels: "rabbitmq.oam.dev/deletion-protection": "false"
}

"autoEnableAllFeatureFlags is always on": test.#ComponentRender & _c & {
	parameter: {version: "4.3", replicas: 3, plugins: ["rabbitmq_shovel"]}
	expect: output: spec: autoEnableAllFeatureFlags: true
}

"plugins and config reach rabbitmq": test.#ComponentRender & _c & {
	parameter: {plugins: ["rabbitmq_shovel", "rabbitmq_stream"], config: "vm_memory_high_watermark.relative = 0.6"}
	expect: output: spec: rabbitmq: {additionalPlugins: ["rabbitmq_shovel", "rabbitmq_stream"], additionalConfig: "vm_memory_high_watermark.relative = 0.6"} @exact()
}

"refuses a plugin name the operator would": test.#ComponentRender & _c & {
	parameter: plugins: ["rabbitmq shovel"]
	expect: error: =~"plugins"
}

"shareWith lets those namespaces' topology use the cluster": test.#ComponentRender & _c & {
	parameter: shareWith: ["orders", "billing"]
	expect: output: metadata: annotations: {"rabbitmq.com/topology-allowed-namespaces": "orders,billing"} @exact()
}

"refuses the cluster's own namespace in shareWith": test.#ComponentRender & _c & {
	parameter: shareWith: ["rabbitmq"]
	expect: error: =~"shareWith lists rabbitmq, the cluster's own namespace"
}

"refuses \"*\" beside other namespaces in shareWith": test.#ComponentRender & _c & {
	parameter: shareWith: ["*", "orders"]
	expect: error: =~"shareWith lists .* beside other namespaces"
}

"service type LoadBalancer": test.#ComponentRender & _c & {
	parameter: service: type: "LoadBalancer"
	expect: output: spec: service: type: "LoadBalancer"
}

"tolerations and affinity reach the pods": test.#ComponentRender & _c & {
	parameter: {
		tolerations: [{key: "brokers", operator: "Exists", effect: "NoSchedule"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100, podAffinityTerm: {topologyKey: "kubernetes.io/hostname"}}]
	}
	expect: output: spec: {
		tolerations: [{key: "brokers", operator: "Exists", effect: "NoSchedule"}] @exact()
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 100}]
	}
}

// --- TLS ---

"tls.issuer has cert-manager make the certificate for the Service and every node, and uses its CA": test.#ComponentRender & _c & {
	parameter: tls: issuer: name: "platform-ca"
	expect: {
		output: spec: tls: {secretName: "events-tls", caSecretName: "events-tls"} @exact()
		outputs: certificate: {
			apiVersion: "cert-manager.io/v1"
			kind:       "Certificate"
			metadata: name: "events-tls"
			spec: {
				secretName: "events-tls"
				issuerRef: {name: "platform-ca", kind: "ClusterIssuer", group: "cert-manager.io"} @exact()
				dnsNames: ["events", "events.rabbitmq", "events.rabbitmq.svc", "*.events-nodes.rabbitmq.svc", "*.events-nodes.rabbitmq.svc.cluster.local"] @exact()
			}
		}
	}
}

"tls.issuer of kind Issuer": test.#ComponentRender & _c & {
	parameter: tls: issuer: {name: "local", kind: "Issuer"}
	expect: outputs: certificate: spec: issuerRef: kind: "Issuer"
}

"tls.secret uses a Secret you made, and makes no Certificate": test.#ComponentRender & _c & {
	parameter: tls: secret: "events-cert"
	expect: {
		output: spec: tls: {secretName: "events-cert"} @exact()
		outputs: certificate?: _|_
	}
}

"caSecret checks clients against another CA": test.#ComponentRender & _c & {
	parameter: {tls: secret: "events-cert", caSecret: "clients-ca"}
	expect: output: spec: tls: {secretName: "events-cert", caSecretName: "clients-ca"} @exact()
}

"requireTLS closes the plain listeners": test.#ComponentRender & _c & {
	parameter: {tls: issuer: name: "platform-ca", requireTLS: true}
	expect: output: spec: tls: disableNonTLSListeners: true
}

"refuses tls with both an issuer and a secret": test.#ComponentRender & _c & {
	parameter: tls: {issuer: name: "platform-ca", secret: "events-cert"}
	expect: error: =~"tls takes an issuer or a secret, not both"
}

"refuses tls with neither": test.#ComponentRender & _c & {
	parameter: tls: {}
	expect: error: =~"tls takes an issuer to make the cluster's certificate, or the Secret holding it"
}

"refuses requireTLS without tls": test.#ComponentRender & _c & {
	parameter: requireTLS: true
	expect: error: =~"requireTLS needs tls"
}

"refuses caSecret without tls": test.#ComponentRender & _c & {
	parameter: caSecret: "clients-ca"
	expect: error: =~"caSecret needs tls"
}

"no TLS by default": test.#ComponentRender & _c & {
	expect: {
		output: spec: tls?: _|_
		outputs: certificate?: _|_
	}
}

// --- isolation ---

"isolation keeps clustering to its own pods, AMQP to its namespace, and the HTTP API to it and the topology operator": test.#ComponentRender & _c & {
	expect: outputs: "network-policy": {
		apiVersion: "networking.k8s.io/v1"
		kind:       "NetworkPolicy"
		metadata: name: "events-rabbitmq"
		spec: {
			podSelector: {matchLabels: _pods} @exact()
			policyTypes: ["Ingress"]
			ingress: [{
				ports: [{port: 4369, protocol: "TCP"}, {port: 25672, protocol: "TCP"}, {port: 35672, endPort: 35682, protocol: "TCP"}] @exact()
				from: [{podSelector: matchLabels: _pods}] @exact()
			}, {
				ports: [{port: 5672}, {port: 5671}] @exact()
				from: [{podSelector: {} @exact()}] @exact()
			}, {
				ports: [{port: 15672}, {port: 15671}] @exact()
				from: [{podSelector: {} @exact()}, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "rabbitmq-system"}] @exact()
			}] @exact()
		}
	}
}

"shareWith opens AMQP to those namespaces, and no more": test.#ComponentRender & _c & {
	parameter: shareWith: ["orders"]
	expect: outputs: "network-policy": spec: ingress: [_, {from: [{podSelector: {}}, {namespaceSelector: matchLabels: {"kubernetes.io/metadata.name": "orders"} @exact()}] @exact()}, {from: [_, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "rabbitmq-system"}] @exact()}] @exact()
}

"shareWith \"*\" opens AMQP to every namespace": test.#ComponentRender & _c & {
	parameter: shareWith: ["*"]
	expect: outputs: "network-policy": spec: ingress: [_, {from: [{podSelector: {}}, {namespaceSelector: {} @exact()}] @exact()}, _] @exact()
}

"the stream plugin opens the stream ports beside AMQP": test.#ComponentRender & _c & {
	parameter: plugins: ["rabbitmq_stream"]
	expect: outputs: "network-policy": spec: ingress: [_, {ports: [{port: 5672}, {port: 5671}, {port: 5552}, {port: 5551}] @exact()}, _] @exact()
}

"monitoring opens 15692 to the monitoring namespace and adds a ServiceMonitor": test.#ComponentRender & _c & {
	parameter: monitoring: true
	expect: outputs: {
		"network-policy": spec: ingress: [_, _, _, {ports: [{port: 15692}] @exact(), from: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "monitoring"}] @exact()}] @exact()
		servicemonitor: {
			kind: "ServiceMonitor"
			metadata: name: "events-rabbitmq"
			spec: {selector: matchLabels: "app.kubernetes.io/name": "events", endpoints: [{port: "prometheus"}]}
		}
	}
}

"isolation off renders no NetworkPolicy": test.#ComponentRender & _c & {
	parameter: isolation: enabled: false
	expect: outputs: "network-policy"?: _|_
}

"isolation.operatorNamespace for an operator someone else runs": test.#ComponentRender & _c & {
	parameter: isolation: operatorNamespace: "brokers-system"
	expect: outputs: "network-policy": spec: ingress: [_, _, {from: [_, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "brokers-system"}]}] @exact()
}

"no ServiceMonitor without monitoring": test.#ComponentRender & _c & {
	expect: outputs: servicemonitor?: _|_
}

// --- status ---

_live: {
	metadata: {generation: *2 | int, labels: "rabbitmq.oam.dev/deletion-protection": "true"}
	status: {
		observedGeneration: *2 | int
		replicas:           *3 | int
		conditions: *[
			{type: "AllReplicasReady", status: "True"},
			{type: "ClusterAvailable", status: "True"},
			{type: "NoWarnings", status: "True"},
			{type: "ReconcileSuccess", status: "True"},
		] | [...]
	}
}

"healthy when every replica is ready, the Service has endpoints and the spec reconciled": test.#ComponentStatus & _c & {
	parameter: replicas: 3
	observed: output: _live
	expect: {
		healthy: true
		message: "3/3 replicas ready"
		details: {host: "events.rabbitmq.svc", amqpPort: "5672", managementPort: "15672", tls: "false", adminSecret: "events-default-user", version: "4.4.2"}
	}
}

"unhealthy until the operator takes up the spec": test.#ComponentStatus & _c & {
	observed: output: _live & {metadata: generation: 3}
	expect: {healthy: false, message: "Waiting for the operator to take up the cluster's spec (generation 3)"}
}

"unhealthy while replicas come up, counting them": test.#ComponentStatus & _c & {
	parameter: replicas: 3
	observed: output: _live & {status: {replicas: 1, conditions: [{type: "AllReplicasReady", status: "False"}, {type: "ClusterAvailable", status: "True"}, {type: "ReconcileSuccess", status: "True"}]}}
	expect: {healthy: false, message: "Waiting for replicas: 1/3 ready"}
}

"a scale down the operator refused says so": test.#ComponentStatus & _c & {
	parameter: replicas: 1
	observed: output: _live & {status: conditions: [{type: "AllReplicasReady", status: "True"}, {type: "ClusterAvailable", status: "True"}, {type: "ReconcileSuccess", status: "False", reason: "UnsupportedOperation", message: "Cluster Scale down not supported"}]}
	expect: {healthy: false, message: "The operator can't reconcile the cluster: scale down isn't supported: put replicas back to 1 or more"}
}

"another reconcile failure gives the operator's message": test.#ComponentStatus & _c & {
	observed: output: _live & {status: conditions: [{type: "AllReplicasReady", status: "True"}, {type: "ClusterAvailable", status: "True"}, {type: "ReconcileSuccess", status: "False", reason: "Error", message: "failed to create StatefulSet"}]}
	expect: {healthy: false, message: "The operator can't reconcile the cluster: failed to create StatefulSet"}
}

"a paused cluster says so, and isn't healthy": test.#ComponentStatus & _c & {
	observed: output: _live & {metadata: labels: "rabbitmq.com/pauseReconciliation": "true"}
	expect: {healthy: false, message: "Paused: the operator leaves this cluster as it is (rabbitmq.com/pauseReconciliation)"}
}

"with requireTLS the details give the TLS ports": test.#ComponentStatus & _c & {
	parameter: {tls: issuer: name: "platform-ca", requireTLS: true}
	observed: output: _live
	expect: details: {amqpPort: "5671", managementPort: "15671", tls: "true"}
}
