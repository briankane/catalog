"flink-cluster": {
	alias: "Flink Cluster (deprecated)"
	annotations: {}
	attributes: workload: type: "autodetects.core.oam.dev"
	description: "Deprecated: use flink/v1alpha1/deployment. A FlinkDeployment running one job, in a namespace of its own, with edit rights there for that namespace's default service account."
	labels: {
		"definition.oam.dev/deprecated":     "true"
		"custom.definition.oam.dev/ui-hidden": "true"
	}
	type: "component"
}

template: {
	// The job's account may edit its own namespace, where the JobManager makes the TaskManagers.
	output: {
		kind:       "RoleBinding"
		apiVersion: "rbac.authorization.k8s.io/v1"
		metadata: {
			name:      parameter.name
			namespace: parameter.namespace
		}
		roleRef: {
			name:     "edit"
			apiGroup: "rbac.authorization.k8s.io"
			kind:     "ClusterRole"
		}
		subjects: [{
			name:      "default"
			kind:      "ServiceAccount"
			namespace: parameter.namespace
		}]
	}
	outputs: flink: {
		kind:       "FlinkDeployment"
		apiVersion: "flink.apache.org/v1beta1"
		metadata: {
			name:      parameter.name
			namespace: parameter.namespace
		}
		spec: {
			flinkConfiguration: "taskmanager.numberOfTaskSlots": parameter.nots
			flinkVersion: parameter.flinkVersion
			image:        parameter.image
			job: {
				jarURI:      parameter.jarURI
				parallelism: parameter.parallelism
				upgradeMode: parameter.upgradeMode
			}
			jobManager: {
				replicas: parameter.replicas
				resource: {
					cpu:    parameter.jmcpu
					memory: parameter.jmmem
				}
			}
			serviceAccount: "default"
			taskManager: resource: {
				cpu:    parameter.tmcpu
				memory: parameter.tmmem
			}
		}
	}
	parameter: {
		// +usage=Task slots per TaskManager, as a string, such as "2"
		nots: string
		// +usage=Flink version, such as v1_20. The operator runs v1_15 and later
		flinkVersion: string
		// +usage=Flink image, such as flink:1.20
		image: string
		// +usage=The FlinkDeployment's name
		name: string
		// +usage=Namespace the FlinkDeployment runs in
		namespace: string
		// +usage=The job's jar, such as local:///opt/flink/examples/streaming/StateMachineExample.jar
		jarURI: string
		// +usage=The job's parallelism, such as 2
		parallelism: int
		// +usage=How the job upgrades: stateless, savepoint or last-state
		upgradeMode: string
		// +usage=JobManager replicas, such as 1
		replicas: int
		// +usage=JobManager CPU, such as 1
		jmcpu: int
		// +usage=JobManager memory, such as 1024m
		jmmem: string
		// +usage=TaskManager CPU, such as 1
		tmcpu: int
		// +usage=TaskManager memory, such as 1024m
		tmmem: string
	}
}
