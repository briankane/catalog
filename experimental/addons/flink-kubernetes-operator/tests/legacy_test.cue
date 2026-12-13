import "vela/test"

_legacy: {
	definition: "../definitions/flink-cluster"
	context: {name: "my-flink-component", namespace: "vela-system", appName: "flink-app-v1"}
}

// 1.4.0's README example.
_readme: {
	name:         "my-flink-cluster"
	namespace:    "flink-cluster"
	nots:         "2"
	flinkVersion: "v1_14"
	image:        "flink:latest"
	jarURI:       "local:///opt/flink/examples/streaming/StateMachineExample.jar"
	parallelism:  2
	upgradeMode:  "stateless"
	replicas:     1
	jmcpu:        1
	jmmem:        "1024m"
	tmcpu:        1
	tmmem:        "1024m"
}

"1.4.0's README example renders the FlinkDeployment it always did": test.#ComponentRender & _legacy & {
	parameter: _readme
	expect: outputs: flink: {
		kind:       "FlinkDeployment"
		apiVersion: "flink.apache.org/v1beta1"
		metadata: {name: "my-flink-cluster", namespace: "flink-cluster"}
		spec: {
			flinkConfiguration: {"taskmanager.numberOfTaskSlots": "2"} @exact()
			flinkVersion: "v1_14"
			image:        "flink:latest"
			job: {jarURI: "local:///opt/flink/examples/streaming/StateMachineExample.jar", parallelism: 2, upgradeMode: "stateless"} @exact()
			jobManager: {replicas: 1, resource: {cpu: 1, memory: "1024m"} @exact()} @exact()
			serviceAccount: "default"
			taskManager: {resource: {cpu: 1, memory: "1024m"} @exact()} @exact()
		} @exact()
	}
}

"the job's account may edit its own namespace, no longer every namespace": test.#ComponentRender & _legacy & {
	parameter: _readme
	expect: output: {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: "my-flink-cluster", namespace: "flink-cluster"}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "edit"}
		subjects: [{kind: "ServiceAccount", name: "default", namespace: "flink-cluster"}] @exact()
	}
}
