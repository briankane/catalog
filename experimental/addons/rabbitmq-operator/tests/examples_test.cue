// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_clusterPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: broker
	  namespace: rabbitmq
	spec:
	  components:
	    - name: events
	      type: rabbitmq-operator/v1alpha1/cluster
	      properties:
	        version: "4.4"
	        replicas: 3
	        storage:
	          size: 20Gi
	        tls:
	          issuer:
	            name: platform-ca
	        shareWith:
	          - orders

	"""#)

_topologyPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-messaging
	  namespace: orders
	spec:
	  components:
	    - name: orders
	      type: rabbitmq-operator/v1alpha1/exchange
	      properties:
	        cluster:
	          name: events
	          namespace: rabbitmq
	    - name: orders-created
	      type: rabbitmq-operator/v1alpha1/queue
	      properties:
	        cluster:
	          name: events
	          namespace: rabbitmq
	      traits:
	        - type: rabbitmq-operator/v1alpha1/binding
	          properties:
	            bindings:
	              - exchange: orders
	                routingKey: order.created
	    - name: orders-api
	      type: rabbitmq-operator/v1alpha1/user
	      properties:
	        cluster:
	          name: events
	          namespace: rabbitmq
	        permissions:
	          - vhost: /
	            read: ^orders
	            write: ^orders

	"""#)

_vhostPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-messaging
	  namespace: orders
	spec:
	  components:
	    - name: orders
	      type: rabbitmq-operator/v1alpha1/vhost
	      properties:
	        cluster:
	          name: events
	          namespace: rabbitmq

	"""#)

_policyPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-messaging
	  namespace: orders
	spec:
	  components:
	    - name: orders-limits
	      type: rabbitmq-operator/v1alpha1/policy
	      properties:
	        cluster:
	          name: events
	          namespace: rabbitmq
	        pattern: ^orders\.
	        definition:
	          max-length: 100000
	          overflow: reject-publish

	"""#)

_shovelPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: move-events
	  namespace: rabbitmq
	spec:
	  components:
	    - name: move-orders
	      type: rabbitmq-operator/v1alpha1/shovel
	      properties:
	        cluster:
	          name: events-44
	        uriSecret: move-events-uris
	        source:
	          queue: orders
	        destination:
	          queue: orders

	"""#)

_connectionPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-api
	  namespace: orders
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: broker
	      type: rabbitmq-operator/v1alpha1/connection
	      properties:
	        name: events
	        namespace: rabbitmq
	  components:
	    - name: orders-api
	      type: webservice
	      properties:
	        image: ghcr.io/example/orders-api:1.0.0
	        env:
	          - name: AMQP_HOST
	            value: '$(source.broker.host)'
	          - name: AMQP_PORT
	            value: '$(source.broker.amqpPort)'
	          - name: AMQP_USERNAME
	            valueFrom:
	              secretKeyRef:
	                name: orders-api-user-credentials
	                key: username
	          - name: AMQP_PASSWORD
	            valueFrom:
	              secretKeyRef:
	                name: orders-api-user-credentials
	                key: password

	"""#)

_cluster44Page: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: broker-44
	  namespace: rabbitmq
	spec:
	  components:
	    - name: events-44
	      type: rabbitmq-operator/v1alpha1/cluster
	      properties:
	        version: "4.4"
	        replicas: 3
	        plugins:
	          - rabbitmq_shovel

	"""#)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: _c.type
	context: {name: _c.name, appName: _page.metadata.name, namespace: _page.metadata.namespace, appNamespace: _page.metadata.namespace}
	parameter: _c.properties
}

"the cluster page's broker: 4.4 on three nodes of 20Gi, TLS from platform-ca, shared with orders": test.#ComponentRender & _comp & {
	_page: _clusterPage
	expect: {
		output: {
			metadata: annotations: "rabbitmq.com/topology-allowed-namespaces": "orders"
			spec: {image: "rabbitmq:4.4.2-management", replicas: 3, persistence: storage: "20Gi", tls: {secretName: "events-tls", caSecretName: "events-tls"}}
		}
		outputs: certificate: spec: issuerRef: name: "platform-ca"
		outputs: "network-policy": spec: ingress: [_, {from: [_, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "orders"}]}, _] @exact()
	}
}

"the topology page's exchange, on the platform broker": test.#ComponentRender & _comp & {
	_page: _topologyPage
	expect: output: spec: {name: "orders", type: "topic", rabbitmqClusterReference: {name: "events", namespace: "rabbitmq"}}
}

"the topology page's queue, bound to orders for order.created": test.#ComponentRender & _comp & {
	_page: _topologyPage
	_i:    1
	traits: [{definition: _topologyPage.spec.components[1].traits[0].type, parameter: _topologyPage.spec.components[1].traits[0].properties}]
	expect: {
		output: spec: {name: "orders-created", type: "quorum", deletionPolicy: "retain"}
		context: outputs: "binding-0": spec: {source: "orders", destination: "orders-created", routingKey: "order.created"}
	}
}

"the topology page's user, with no password in sight": test.#ComponentRender & _comp & {
	_page: _topologyPage
	_i:    2
	expect: {
		output: spec: {usernameFromMeta: true, importCredentialsSecret?: _|_}
		outputs: "permission-default": spec: permissions: {configure: "", read: "^orders", write: "^orders"}
	}
}

"the vhost page's vhost": test.#ComponentRender & _comp & {
	_page: _vhostPage
	expect: output: spec: {name: "orders", defaultQueueType: "quorum", deletionPolicy: "retain"}
}

"the policy page's length limit on the orders queues": test.#ComponentRender & _comp & {
	_page: _policyPage
	expect: output: spec: {pattern: #"^orders\."#, definition: {"max-length": 100000, overflow: "reject-publish"} @exact()}
}

"the shovel page's move, queue to queue, on the new cluster": test.#ComponentRender & _comp & {
	_page: _shovelPage
	expect: output: spec: {rabbitmqClusterReference: {name: "events-44"} @exact(), uriSecret: name: "move-events-uris", srcQueue: "orders", destQueue: "orders", ackMode: "on-confirm"}
}

"the upgrading guide's new cluster, with the shovel plugin": test.#ComponentRender & _comp & {
	_page: _cluster44Page
	expect: output: spec: {image: "rabbitmq:4.4.2-management", replicas: 3, rabbitmq: additionalPlugins: ["rabbitmq_shovel"]}
}

"the connection page's source reads the platform broker": test.#SourceExec & {
	definition: _connectionPage.spec.sources[0].type
	crds: ["crds/rabbitmq.yaml"]
	context: {name: "orders-api", namespace: _connectionPage.metadata.namespace}
	parameter: _connectionPage.spec.sources[0].properties
	resources: [{
		apiVersion: "rabbitmq.com/v1beta1"
		kind:       "RabbitmqCluster"
		metadata: {name: "events", namespace: "rabbitmq"}
		spec: image: "rabbitmq:4.4.2-management"
	}]
	expect: output: {host: "events.rabbitmq.svc", amqpPort: 5672, adminSecret: "events-default-user"}
}

// The app's env names the Secret the topology page's user writes, and reads nothing from a value.
_appEnv: _connectionPage.spec.components[0].properties.env & [_, _, {valueFrom: secretKeyRef: name: "\(_topologyPage.spec.components[2].name)-user-credentials"}, {valueFrom: secretKeyRef: name: "\(_topologyPage.spec.components[2].name)-user-credentials"}]
