import "vela/test"

_connect: {
	definition: "spark/v1alpha1/connect"
	context: {name: "notebook", namespace: "analytics"}
}

_csc: {
	runAsNonRoot:             true
	runAsUser:                185
	runAsGroup:               185
	allowPrivilegeEscalation: false
	capabilities: drop: ["ALL"]
	seccompProfile: type: "RuntimeDefault"
}

"the least a Connect server takes: the operator's Spark, one executor, as the spark service account": test.#ComponentRender & _connect & {
	expect: output: {
		apiVersion: "sparkoperator.k8s.io/v1alpha1"
		kind:       "SparkConnect"
		metadata: name: "notebook"
		spec: {
			sparkVersion: "4.2.1"
			image:        "apache/spark:4.2.1"
			server: {
				cores:  1
				memory: "1g"
				template: {
					spec: {
						serviceAccountName: "spark"
						securityContext: {runAsNonRoot: true, runAsUser: 185, runAsGroup: 185, seccompProfile: type: "RuntimeDefault"}
						containers: [{name: "spark-kubernetes-driver", securityContext: _csc}]
					} @exact()
				}
			} @exact()
			executor: {
				instances: 1
				cores:     1
				memory:    "512m"
				template: {
					spec: {
						securityContext: {runAsNonRoot: true, runAsUser: 185, runAsGroup: 185, seccompProfile: type: "RuntimeDefault"}
						containers: [{name: "spark-kubernetes-executor", securityContext: _csc}]
					} @exact()
				}
			} @exact()
		} @exact()
	}
}

"sizes, GPUs and placement for the server and its executors": test.#ComponentRender & _connect & {
	parameter: {
		server: {cores: 2, coreLimit: "2", memory: "4g", gpu: quantity: 1, nodeSelector: pool: "spark", tolerations: [{key: "gpu", operator: "Exists"}]}
		executor: {instances: 4, cores: 2, memory: "4g", gpu: {name: "amd.com/gpu", quantity: 1}}
	}
	expect: output: spec: {
		server: {
			cores:     2
			coreLimit: "2"
			memory:    "4g"
			gpu: {name: "nvidia.com/gpu", quantity: 1} @exact()
			template: spec: {
				serviceAccountName: "spark"
				nodeSelector: {pool: "spark"} @exact()
				tolerations: [{key: "gpu", operator: "Exists"}] @exact()
			}
		}
		executor: {instances: 4, cores: 2, memory: "4g", gpu: {name: "amd.com/gpu", quantity: 1} @exact()}
	}
}

"sparkConf, dependencies and dynamic allocation": test.#ComponentRender & _connect & {
	parameter: {
		sparkConf: "spark.sql.shuffle.partitions": "64"
		hadoopConf: "fs.s3a.path.style.access":    "true"
		deps: packages: ["org.apache.hadoop:hadoop-aws:3.4.1"]
		dynamicAllocation: {minExecutors: 0, maxExecutors: 8}
	}
	expect: output: spec: {
		sparkConf: {"spark.sql.shuffle.partitions": "64"} @exact()
		hadoopConf: {"fs.s3a.path.style.access": "true"} @exact()
		deps: {packages: ["org.apache.hadoop:hadoop-aws:3.4.1"]} @exact()
		dynamicAllocation: {enabled: true, minExecutors: 0, maxExecutors: 8} @exact()
	}
}

"refuses an owned sparkConf key": test.#ComponentRender & _connect & {
	parameter: sparkConf: "spark.kubernetes.namespace": "kube-system"
	expect: error: =~"sparkConf spark.kubernetes.namespace is the operator's to set"
}

"not healthy while the server starts": test.#ComponentStatus & _connect & {
	expect: {healthy: false, message: "Starting the Spark Connect server", details: state: "NEW"}
}

"not healthy while provisioning": test.#ComponentStatus & _connect & {
	observed: output: status: state: "Provisioning"
	expect: {healthy: false, message: "Starting the Spark Connect server", details: state: "Provisioning"}
}

"healthy once ready, with the address clients connect to": test.#ComponentStatus & _connect & {
	observed: output: {
		metadata: namespace: "analytics"
		status: {
			state: "Ready"
			conditions: [{type: "ServerPodReady", status: "True", reason: "ServerPodReady", message: "Server pod is ready"}]
			server: {podName: "notebook-server", podIp: "10.42.0.12", serviceName: "notebook-server"}
			executors: {running: 2}
		}
	}
	expect: {
		healthy: true
		message: "Ready at sc://notebook-server.analytics.svc:15002"
		details: {state: "Ready", endpoint: "sc://notebook-server.analytics.svc:15002", serverPod: "notebook-server", executors: "2 running"} @exact()
	}
}

"not healthy when the server pod isn't ready, saying why": test.#ComponentStatus & _connect & {
	observed: output: status: {
		state: "NotReady"
		conditions: [{type: "ServerPodReady", status: "False", reason: "ServerPodNotReady", message: "Server pod is not ready: containers with unready status: [spark-kubernetes-driver]"}]
	}
	expect: {healthy: false, message: "Not ready: Server pod is not ready: containers with unready status: [spark-kubernetes-driver]"}
}

"not healthy once failed": test.#ComponentStatus & _connect & {
	observed: output: status: state: "Failed"
	expect: {healthy: false, message: "Failed"}
}

"refuses an owned sparkConf key beside ordinary ones": test.#ComponentRender & _connect & {
	parameter: sparkConf: {"spark.sql.shuffle.partitions": "64", "spark.kubernetes.namespace": "kube-system"}
	expect: error: =~"sparkConf spark.kubernetes.namespace is the operator's to set"
}
