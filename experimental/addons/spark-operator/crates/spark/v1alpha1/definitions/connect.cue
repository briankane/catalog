import (
	"list"
	"strings"
)

connect: {
	type:        "component"
	alias:       "Spark Connect Server"
	description: "A long-running Spark Connect server the Kubeflow Spark Operator keeps up, with its executors, which notebooks and applications attach to over gRPC at sc://<service>.<namespace>.svc:15002."
	attributes: {
		workload: {
			definition: {
				apiVersion: "sparkoperator.k8s.io/v1alpha1"
				kind:       "SparkConnect"
			}
			type: "sparkconnects.sparkoperator.k8s.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.state | "") == "Ready"
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_state: *_s.state | ""
				_why: [for c in *_s.conditions | [] if c.type == "ServerPodReady" && c.status != "True" if c.message != _|_ {c.message}]
				message: [
					if _state == "Ready" if _s.server.serviceName != _|_ {"Ready at sc://\(_s.server.serviceName).\(context.output.metadata.namespace).svc:15002"},
					if _state == "Ready" {"Ready"},
					if _state == "NotReady" if len(_why) > 0 {"Not ready: \(_why[0])"},
					if _state == "NotReady" {"Not ready"},
					if _state == "Failed" if len(_why) > 0 {"Failed: \(_why[0])"},
					if _state == "Failed" {"Failed"},
					"Starting the Spark Connect server",
				][0]
				"""#
			details: #"""
				import (
					"list"
					"strings"
				)

				$s: *context.output.status | {}
				state: [if $s.state != _|_ if $s.state != "" {$s.state}, "NEW"][0]
				if $s.server.serviceName != _|_ {endpoint: "sc://\($s.server.serviceName).\(context.output.metadata.namespace).svc:15002"}
				if $s.server.podName != _|_ {serverPod: $s.server.podName}
				$ex: *$s.executors | {}
				$keys: list.SortStrings([for k, _ in $ex {k}])
				if len($keys) > 0 {executors: strings.Join([for k in $keys {"\($ex[k]) \(k)"}], ", ")}
				"""#
		}
	}
}

template: {
	// A taint the pods tolerate.
	#Toleration: {
		// +usage=Taint key; leave empty with operator Exists to tolerate every taint
		key?: string
		// +usage=Equal matches the taint's value; Exists matches any value
		operator: *"Equal" | "Exists"
		// +usage=Taint value, with operator Equal
		value?: string
		// +usage=Taint effect to tolerate; leave empty for every effect
		effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
		// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
		// +ui:label=Toleration Seconds
		tolerationSeconds?: int
	}
	#GPU: {
		// +usage=The device resource GPUs are counted as. Default: nvidia.com/gpu
		// +ui:label=Resource
		// +ui:placeholder=nvidia.com/gpu
		name: *"nvidia.com/gpu" | =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?/gpu$"
		// +usage=How many
		// +ui:label=Quantity
		quantity: int & >=1
	}

	// What every Spark container runs as: apache/spark's own user, and nothing beyond it.
	_podSecurity: {
		runAsNonRoot: true
		runAsUser:    185
		runAsGroup:   185
		seccompProfile: type: "RuntimeDefault"
	}
	_containerSecurity: _podSecurity & {
		allowPrivilegeEscalation: false
		capabilities: drop: ["ALL"]
	}
	_owned: ["spark.kubernetes.namespace", "spark.kubernetes.driver.pod.name", "spark.kubernetes.driver.master", "spark.master", "spark.kubernetes.driver.podTemplateFile", "spark.kubernetes.executor.podTemplateFile", "spark.kubernetes.driver.podTemplateContainerName", "spark.kubernetes.executor.podTemplateContainerName", "spark.kubernetes.driver.container.image", "spark.kubernetes.executor.container.image"]
	_ownedPrefixes: ["spark.kubernetes.authenticate.", "spark.kubernetes.driver.label.sparkoperator.k8s.io/", "spark.kubernetes.executor.label.sparkoperator.k8s.io/", "spark.kubernetes.driver.annotation.sparkoperator.k8s.io/", "spark.kubernetes.executor.annotation.sparkoperator.k8s.io/"]

	let S = parameter.server
	let E = parameter.executor

	output: {
		apiVersion: "sparkoperator.k8s.io/v1alpha1"
		kind:       "SparkConnect"
		metadata: name: context.name
		spec: {
			sparkVersion: parameter.sparkVersion
			image:        parameter.image
			// The server's pod is the operator's, from this template: the typed fields alone, never a pod of any shape.
			server: {
				cores:  S.cores
				memory: S.memory
				for k in ["coreRequest", "coreLimit"] if S[k] != _|_ {(k): S[k]}
				if S.gpu != _|_ {gpu: {name: S.gpu.name, quantity: S.gpu.quantity}}
				template: spec: {
					serviceAccountName: S.serviceAccount
					if S.nodeSelector != _|_ {nodeSelector: S.nodeSelector}
					if S.tolerations != _|_ {tolerations: S.tolerations}
					securityContext: _podSecurity
					containers: [{name: "spark-kubernetes-driver", securityContext: _containerSecurity}]
				}
			}
			executor: {
				instances: E.instances
				cores:     E.cores
				memory:    E.memory
				for k in ["coreRequest", "coreLimit"] if E[k] != _|_ {(k): E[k]}
				if E.gpu != _|_ {gpu: {name: E.gpu.name, quantity: E.gpu.quantity}}
				// Spark takes the executor's container from this template by name, and refuses a template without one.
				template: spec: {
					if E.nodeSelector != _|_ {nodeSelector: E.nodeSelector}
					if E.tolerations != _|_ {tolerations: E.tolerations}
					securityContext: _podSecurity
					containers: [{name: "spark-kubernetes-executor", securityContext: _containerSecurity}]
				}
			}
			for k in ["sparkConf", "hadoopConf", "deps"] if parameter[k] != _|_ {(k): parameter[k]}
			if parameter.dynamicAllocation != _|_ {dynamicAllocation: {enabled: true, parameter.dynamicAllocation}}
		}
	}

	errs: [
		for conf in ["sparkConf", "hadoopConf"] if parameter[conf] != _|_ for k, _ in parameter[conf] {
			let Key = [if conf == "hadoopConf" {"spark.hadoop.\(k)"}, k][0]
			if list.Contains(_owned, Key) || len([for p in _ownedPrefixes if strings.HasPrefix(Key, p) {p}]) > 0 {
				"\(conf) \(k) is the operator's to set"
			}
		},
	]

	parameter: {
		// +usage=The image the server and executors run, holding Spark. Default: apache/spark:4.2.1, the Spark the operator itself runs
		// +ui:label=Image
		// +ui:placeholder=apache/spark:4.2.1
		image: *"apache/spark:4.2.1" | string
		// +usage=The Spark version in the image. Default: 4.2.1
		// +ui:label=Spark Version
		sparkVersion: *"4.2.1" | =~"^[0-9]+\\.[0-9]+(\\.[0-9]+)?$"
		// +usage=The Connect server, which clients talk to and which plans their queries. The operator makes its pod once: delete the pod to apply a change here
		// +ui:label=Server
		server: {
			// +usage=CPU cores the server requests. Default: 1
			// +ui:label=Cores
			cores: *1 | int & >=1
			// +usage=CPU the server requests in place of cores, in cores (0.5) or millicores (500m)
			// +ui:advanced
			// +ui:label=Core Request
			// +ui:type=CPU
			coreRequest?: =~"^[0-9]+(\\.[0-9]+)?m?$"
			// +usage=The most CPU the server may use, in cores (2) or millicores (1500m)
			// +ui:advanced
			// +ui:label=Core Limit
			// +ui:type=CPU
			coreLimit?: =~"^[0-9]+(\\.[0-9]+)?m?$"
			// +usage=JVM memory, as Spark writes it, such as 1g. Default: 1g
			// +ui:label=Memory
			// +ui:placeholder=1g
			memory: *"1g" | =~"^[0-9]+[kmgtKMGT]?$"
			// +usage=GPUs for the server
			// +ui:advanced
			// +ui:label=GPU
			gpu?: #GPU
			// +usage=The service account the server runs as, which needs to make executor pods: the spark/v1alpha1/service-account component's. Default: spark
			// +ui:label=Service Account
			serviceAccount: *"spark" | =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Run the server only on nodes with these labels
			// +ui:advanced
			// +ui:label=Node Selector
			nodeSelector?: [string]: string
			// +usage=Taints the server tolerates
			// +ui:advanced
			// +ui:label=Tolerations
			tolerations?: [...#Toleration]
		}
		// +usage=The executors, which run the queries' tasks
		// +ui:label=Executor
		executor: {
			// +usage=How many executors. Default: 1
			// +ui:label=Instances
			instances: *1 | int & >=0
			// +usage=CPU cores per executor. Default: 1
			// +ui:label=Cores
			cores: *1 | int & >=1
			// +usage=CPU each executor requests in place of cores, in cores (0.5) or millicores (500m)
			// +ui:advanced
			// +ui:label=Core Request
			// +ui:type=CPU
			coreRequest?: =~"^[0-9]+(\\.[0-9]+)?m?$"
			// +usage=The most CPU each executor may use, in cores (2) or millicores (1500m)
			// +ui:advanced
			// +ui:label=Core Limit
			// +ui:type=CPU
			coreLimit?: =~"^[0-9]+(\\.[0-9]+)?m?$"
			// +usage=JVM memory per executor, as Spark writes it, such as 512m. Default: 512m
			// +ui:label=Memory
			// +ui:placeholder=512m
			memory: *"512m" | =~"^[0-9]+[kmgtKMGT]?$"
			// +usage=GPUs per executor
			// +ui:advanced
			// +ui:label=GPU
			gpu?: #GPU
			// +usage=Run the executors only on nodes with these labels
			// +ui:advanced
			// +ui:label=Node Selector
			nodeSelector?: [string]: string
			// +usage=Taints the executors tolerate
			// +ui:advanced
			// +ui:label=Tolerations
			tolerations?: [...#Toleration]
		}
		// +usage=Spark properties, as --conf takes them, such as spark.sql.shuffle.partitions. Those the operator sets itself, such as spark.kubernetes.namespace and spark.kubernetes.authenticate.*, are refused
		// +ui:label=Spark Configuration
		sparkConf?: [string]: string
		// +usage=Hadoop properties, without their spark.hadoop. prefix, such as fs.s3a.endpoint
		// +ui:advanced
		// +ui:label=Hadoop Configuration
		hadoopConf?: [string]: string
		// +usage=What the server needs beyond the image, fetched before it starts
		// +ui:advanced
		// +ui:label=Dependencies
		deps?: {
			// +usage=Jars to add to the classpath, as local:// paths or URLs
			jars?: [...string]
			// +usage=Maven coordinates of jars to fetch, groupId:artifactId:version
			packages?: [...string]
			// +usage=groupId:artifactId pairs to leave out when resolving packages
			// +ui:label=Exclude Packages
			excludePackages?: [...string]
			// +usage=More Maven repositories to fetch packages from
			repositories?: [...string]
		}
		// +usage=Let Spark add and remove executors as the queries need, between minExecutors and maxExecutors
		// +ui:advanced
		// +ui:label=Dynamic Allocation
		dynamicAllocation?: {
			// +usage=Executors to start with
			// +ui:label=Initial Executors
			initialExecutors?: int & >=0
			// +usage=The fewest executors
			// +ui:label=Min Executors
			minExecutors?: int & >=0
			// +usage=The most executors
			// +ui:label=Max Executors
			maxExecutors: int & >=1
		}
	}
}
