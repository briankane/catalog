// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_ex1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: shop
	spec:
	  components:
	    - name: orders
	      type: nats/v1alpha1/stream
	      properties:
	        name: ORDERS
	        subjects: ["orders.>"]
	        replicas: 3
	        retention: workqueue
	        maxAge: 72h
	        maxBytes: 10Gi
	        duplicateWindow: 2m
	"""#)

_ex2: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: order-worker
	  namespace: shop
	spec:
	  components:
	    - name: order-worker
	      type: webservice
	      properties:
	        image: ghcr.io/example/order-worker:1.0.0
	      traits:
	        - type: nats/v1alpha1/consumer
	          properties:
	            stream: ORDERS
	            filterSubjects: ["orders.created", "orders.paid"]
	            ackWait: 30s
	            maxDeliver: 5
	            backoff: [1s, 5s, 30s]
	"""#)

_ex3: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-config
	  namespace: shop
	spec:
	  components:
	    - name: config
	      type: nats/v1alpha1/key-value
	      properties:
	        history: 5
	        ttl: 24h
	        maxValueSize: 64Ki
	"""#)

_ex4: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-assets
	  namespace: shop
	spec:
	  components:
	    - name: assets
	      type: nats/v1alpha1/object-store
	      properties:
	        replicas: 3
	        maxBytes: 20Gi
	        compression: true
	"""#)

_ex5: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-nats
	  namespace: shop
	spec:
	  components:
	    - name: shop
	      type: nats/v1alpha1/account
	      properties:
	        credentials:
	          creds:
	            secret: shop-nats-creds
	"""#)

_ex6: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: storefront
	  namespace: shop
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: nats
	      type: nats/v1alpha1/connection
	      properties:
	        account: shop
	  components:
	    - name: storefront
	      type: webservice
	      properties:
	        image: ghcr.io/example/storefront:1.0.0
	        env:
	          - name: NATS_URL
	            value: '$(source.nats.url)'
	          - name: NATS_CREDS_SECRET
	            value: '$(source.nats.credentialsSecret)'
	"""#)
"the stream page's example renders: ORDERS on three servers, as a work queue": test.#ComponentRender & {
	definition: _ex1.spec.components[0].type
	context: {name: _ex1.spec.components[0].name, namespace: _ex1.metadata.namespace}
	parameter: _ex1.spec.components[0].properties
	expect: output: spec: {
		name: "ORDERS"
		subjects: ["orders.>"]
		storage:         "file"
		replicas:        3
		retention:       "workqueue"
		discard:         "old"
		maxAge:          "72h"
		maxBytes:        10737418240
		duplicateWindow: "2m"
		preventDelete:   true
	} @exact()
}

"the consumer page's example renders: a pull consumer with backoff, and its env": test.#TraitRender & {
	definition: _ex2.spec.components[0].traits[0].type
	context: {name: _ex2.spec.components[0].name, namespace: _ex2.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "order-worker", spec: template: spec: containers: [{name: "order-worker", image: _ex2.spec.components[0].properties.image}]}
	parameter: _ex2.spec.components[0].traits[0].properties
	expect: {
		outputs: consumer: spec: {
			streamName:  "ORDERS"
			durableName: "order-worker"
			filterSubjects: ["orders.created", "orders.paid"]
			ackPolicy:     "explicit"
			deliverPolicy: "all"
			ackWait:       "30s"
			maxDeliver:    5
			backoff: ["1s", "5s", "30s"]
		} @exact()
		output: spec: template: spec: containers: [{env: [{name: "NATS_STREAM", value: "ORDERS"}, {name: "NATS_CONSUMER", value: "order-worker"}]}]
	}
}

"the key-value page's example renders: five values a key for a day": test.#ComponentRender & {
	definition: _ex3.spec.components[0].type
	context: {name: _ex3.spec.components[0].name, namespace: _ex3.metadata.namespace}
	parameter: _ex3.spec.components[0].properties
	expect: output: spec: {bucket: "config", history: 5, ttl: "24h", maxValueSize: 65536, storage: "file", replicas: 1, preventDelete: true} @exact()
}

"the object store page's example renders: three replicas, compressed": test.#ComponentRender & {
	definition: _ex4.spec.components[0].type
	context: {name: _ex4.spec.components[0].name, namespace: _ex4.metadata.namespace}
	parameter: _ex4.spec.components[0].properties
	expect: output: spec: {bucket: "assets", replicas: 3, maxBytes: 21474836480, compression: true, storage: "file", preventDelete: true} @exact()
}

"the account page's example renders: a creds Secret by name": test.#ComponentRender & {
	definition: _ex5.spec.components[0].type
	context: {name: _ex5.spec.components[0].name, namespace: _ex5.metadata.namespace}
	parameter: _ex5.spec.components[0].properties
	expect: output: {
		metadata: {name: "shop", namespace: "shop"}
		spec: {name: "shop", creds: {secret: name: "shop-nats-creds", file: "nats.creds"}} @exact()
	}
}

"the connection page's example renders: the URL and the account's Secret": test.#SourceExec & {
	definition: _ex6.spec.sources[0].type
	crds: ["crds/accounts.yaml"]
	context: {name: _ex6.spec.sources[0].name, namespace: _ex6.metadata.namespace}
	parameter: _ex6.spec.sources[0].properties
	resources: [{
		apiVersion: "apps/v1"
		kind:       "StatefulSet"
		metadata: {name: "nats", namespace: "nats"}
		spec: {
			replicas: 1
			serviceName: "nats-headless"
			selector: matchLabels: app: "nats"
			template: {
				metadata: labels: app: "nats"
				spec: containers: [{name: "nats", image: "nats:2.15.3-alpine"}]
			}
		}
	}, {
		apiVersion: "v1"
		kind:       "Service"
		metadata: {name: "nats", namespace: "nats"}
		spec: {selector: app: "nats", ports: [{name: "nats", port: 4222}]}
	}, {
		apiVersion: "jetstream.nats.io/v1beta2"
		kind:       "Account"
		metadata: {name: "shop", namespace: "shop"}
		spec: user: {secret: name: "shop-nats", user: "username", password: "password"}
	}]
	expect: output: {url: "nats://nats.nats.svc:4222", credentialsSecret: "shop-nats", credentialsKind: "user"}
}
