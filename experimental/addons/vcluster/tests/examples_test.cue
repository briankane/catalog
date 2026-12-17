import (
	"encoding/yaml"
	"vela/test"
)

// The examples on the definition's page, word for word, each rendered with its first component's properties.
_example: {
	_app: _
	_c:   _app.spec.components[0]
	definition: "vcluster/v1alpha1/vcluster"
	parameter:  _c.properties
	context: {name: _c.name, appName: _app.metadata.name, namespace: _app.metadata.namespace, appNamespace: _app.metadata.namespace}
	mocks: "vela/helm": "#Render": $returns: resources: [
		{apiVersion: "apps/v1", kind: "StatefulSet", metadata: {name: _c.name, namespace: "vcluster-\(_c.name)"}},
	]
}

_team: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: vcluster-payments
	  namespace: vela-system
	spec:
	  components:
	    - name: payments
	      type: vcluster/v1alpha1/vcluster
	      properties:
	        kubernetesVersion: v1.35.12
	        isolation: true
	        quota: {cpu: "8", memory: 16Gi, pods: 50}
	        namespaces: [payments]
	        cluster:
	          labels: {team: payments, env: dev}
	          alias: Payments (dev)
	"""#)

"the team example registers payments behind a quota": test.#ComponentRender & _example & {
	_app: _team
	expect: {
		calls: "vela/helm": "#Render": [{$params: values: policies: resourceQuota: {enabled: true, quota: {"requests.cpu": "8", "requests.memory": "16Gi", "count/pods": 50}}}]
		outputs: "cluster-secret": metadata: {name: "payments", labels: {team: "payments", env: "dev"}}
	}
}

_spokeExample: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: vcluster-eu
	  namespace: vela-system
	spec:
	  components:
	    - name: eu-dev
	      type: vcluster/v1alpha1/vcluster
	      properties:
	        namespaces: [shop]
	        expose: {type: LoadBalancer}
	        cluster:
	          labels: {region: eu}
	  policies:
	    - name: eu
	      type: topology
	      properties: {clusters: [eu-1]}
	"""#)

"the spoke example is registered by a mover on the hub": test.#ComponentRender & _example & {
	_app: _spokeExample
	context: cluster: _app.spec.policies[0].properties.clusters[0]
	expect: outputs: "register-deployment": {kind: "Deployment", metadata: {name: "vc-eu-dev-register", namespace: "vela-system"}}
}

_sandbox: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: sandbox
	  namespace: team-a
	spec:
	  components:
	    - name: sandbox
	      type: vcluster/v1alpha1/vcluster
	      properties:
	        register: false
	        persistence: {size: 10Gi}
	"""#)

"the sandbox example makes an unregistered virtual cluster outside vela-system": test.#ComponentRender & _example & {
	_app: _sandbox
	expect: {
		calls: "vela/helm": "#Render": [{$params: values: controlPlane: statefulSet: persistence: volumeClaim: size: "10Gi"}]
		outputs: "cluster-secret"?: _|_
	}
}
