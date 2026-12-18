import (
	"encoding/yaml"
	"vela/test"
)

// The examples on the docs' pages, word for word, each rendered with its first component's properties.
_example: {
	_app: _
	_c:   _app.spec.components[0]
	definition: "cluster-api/v1alpha1/cluster"
	parameter:  _c.properties
	context: {name: _c.name, appName: _app.metadata.name, namespace: _app.metadata.namespace, appNamespace: _app.metadata.namespace}
}

_dev: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: cluster-dev
	  namespace: vela-system
	spec:
	  components:
	    - name: dev
	      type: cluster-api/v1alpha1/cluster
	      properties:
	        class: quick-start
	        kubernetesVersion: v1.34.0
	        network:
	          pods: ["192.168.0.0/16"]
	          services: ["10.128.0.0/12"]
	          serviceDomain: cluster.local
	        workers:
	          - name: md-0
	            class: default-worker
	            replicas: 1
	        variables:
	          imageRepository: ""
	        cluster:
	          labels:
	            env: dev
	          alias: Dev (CAPD)
	"""#)

"the definition page's development cluster": test.#ComponentRender & _example & {
	_app: _dev
	expect: {
		output: spec: topology: workers: machineDeployments: [{name: "md-0", replicas: 1}]
		outputs: "cluster-secret": metadata: {name: "dev", labels: env: "dev"}
	}
}

_prod: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: cluster-prod-eu
	  namespace: vela-system
	spec:
	  components:
	    - name: prod-eu
	      type: cluster-api/v1alpha1/cluster
	      properties:
	        class: aws-standard
	        classNamespace: capi-classes
	        kubernetesVersion: v1.34.2
	        controlPlane:
	          replicas: 3
	        workers:
	          - name: general
	            class: default-worker
	            autoscaling:
	              min: 3
	              max: 12
	        variables:
	          region: eu-west-1
	          sshKeyName: platform
	        cluster:
	          labels:
	            env: prod
	            region: eu-west-1
	  policies:
	    - name: keep-the-cluster
	      type: garbage-collect
	      properties:
	        rules:
	          - selector:
	              componentTypes: [cluster-api/v1alpha1/cluster]
	              resourceTypes: [Cluster]
	            strategy: never
	"""#)

"the definition page's production cluster on AWS": test.#ComponentRender & _example & {
	_app: _prod
	expect: output: spec: topology: {
		classRef: {name: "aws-standard", namespace: "capi-classes"}
		controlPlane: replicas: 3
		workers: machineDeployments: [{name: "general", replicas?: _|_}]
		variables: [{name: "region", value: "eu-west-1"}, {name: "sshKeyName", value: "platform"}]
	}
}

_quick: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: cluster-dev
	  namespace: vela-system
	spec:
	  components:
	    - name: dev
	      type: cluster-api/v1alpha1/cluster
	      properties:
	        class: quick-start
	        kubernetesVersion: v1.34.0
	        workers:
	          - name: md-0
	            class: default-worker
	            replicas: 1
	"""#)

"the guide's and the README's cluster": test.#ComponentRender & _example & {
	_app: _quick
	expect: output: metadata: {name: "dev", namespace: "capi-clusters"}
}
