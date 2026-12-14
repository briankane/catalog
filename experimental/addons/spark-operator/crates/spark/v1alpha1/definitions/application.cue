import (
	"list"
	"strings"
)

application: {
	type:        "component"
	alias:       "Spark Application"
	description: "A Spark application the Kubeflow Spark Operator submits and runs to the end: a driver and its executors, from a jar, a Python file or an R script in the image or fetched as a dependency. Changing it runs it again."
	attributes: {
		workload: {
			definition: {
				apiVersion: "sparkoperator.k8s.io/v1beta2"
				kind:       "SparkApplication"
			}
			type: "sparkapplications.sparkoperator.k8s.io"
		}
		status: {
			// Waiting, running or finished is a run doing its job, so only a failure is unhealthy. A workflow that must wait
			// for the run to finish uses the spark/v1alpha1/wait step.
			healthPolicy: #"""
				_state: *context.output.status.applicationState.state | ""
				isHealth: _state != "FAILED" && _state != "SUBMISSION_FAILED"
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_state: *_s.applicationState.state | ""
				_err: *_s.applicationState.errorMessage | ""
				_running: len([for _, v in *_s.executorState | {} if v == "RUNNING" {v}])
				_attempts: *_s.executionAttempts | 0
				message: [
					if _state == "FAILED" if _err != "" {"Failed: \(_err)"},
					if _state == "FAILED" {"Failed"},
					if _state == "SUBMISSION_FAILED" if _err != "" {"Submission failed: \(_err)"},
					if _state == "SUBMISSION_FAILED" {"Submission failed"},
					if _state == "FAILING" if _err != "" {"Failing: \(_err)"},
					if _state == "FAILING" {"Failing"},
					if _state == "SUBMITTED" {"Submitted"},
					if _state == "RUNNING" if _running == 0 {"Running: starting executors"},
					if _state == "RUNNING" if _running == 1 {"Running: 1 executor"},
					if _state == "RUNNING" {"Running: \(_running) executors"},
					if _state == "SUCCEEDING" {"Finishing"},
					if _state == "COMPLETED" if _s.terminationTime != _|_ {"Completed at \(_s.terminationTime)"},
					if _state == "COMPLETED" {"Completed"},
					if _state == "SUSPENDING" || _state == "SUSPENDED" {"Suspended: waiting in a queue"},
					if _state == "RESUMING" {"Resuming"},
					if _state == "INVALIDATING" {"Running again after a change"},
					if _state == "PENDING_RERUN" if _attempts > 0 {"Waiting to run again (attempt \(_attempts) done)"},
					if _state == "PENDING_RERUN" {"Waiting to run again"},
					if _state == "UNKNOWN" {"The driver's state is unknown"},
					"Waiting for the Spark operator to pick it up",
				][0]
				"""#
			details: #"""
				import (
					"list"
					"strings"
				)

				$s: *context.output.status | {}
				$state: *$s.applicationState.state | ""
				state: [if $state != "" {$state}, "NEW"][0]
				if $s.sparkApplicationId != _|_ {applicationId: $s.sparkApplicationId}
				if $s.driverInfo.podName != _|_ {driverPod: $s.driverInfo.podName}
				if $s.driverInfo.webUIServiceName != _|_ {sparkUI: "\($s.driverInfo.webUIServiceName):\(*$s.driverInfo.webUIPort | 4040)"}
				$ex: *$s.executorState | {}
				$states: list.SortStrings([for k, _ in {for _, v in $ex {(v): true}} {k}])
				if len($states) > 0 {
					executors: strings.Join([for st in $states {"\(len([for _, v in $ex if v == st {v}])) \(st)"}], ", ")
				}
				if (*$s.executionAttempts | 0) > 0 {attempts: "\($s.executionAttempts)"}
				if $s.terminationTime != _|_ {finished: $s.terminationTime}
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

	// An environment variable, a value or a key of a Secret.
	#Env: {
		// +usage=Variable name
		name: =~"^[-._a-zA-Z][-._a-zA-Z0-9]*$"
		// +usage=Its value
		value?: string
		// +usage=A key of a Secret in the application's namespace to take the value from instead
		// +ui:label=From Secret
		secret?: {
			// +usage=The Secret's name
			// +ui:type=SecretSelect
			name: string
			// +usage=The key in the Secret
			// +ui:type=SecretKeySelect
			key: string
		}
	}

	// What the driver and the executors take alike.
	#Pod: {
		// +usage=CPU cores, which Spark reads as spark.driver.cores or spark.executor.cores, and the pod requests. Default: 1
		// +ui:label=Cores
		cores: *1 | int & >=1
		// +usage=CPU the pod requests in place of cores, in cores (0.5) or millicores (500m)
		// +ui:advanced
		// +ui:label=Core Request
		// +ui:type=CPU
		coreRequest?: =~"^[0-9]+(\\.[0-9]+)?m?$"
		// +usage=The most CPU the pod may use, in cores (2) or millicores (1500m)
		// +ui:advanced
		// +ui:label=Core Limit
		// +ui:type=CPU
		coreLimit?: =~"^[0-9]+(\\.[0-9]+)?m?$"
		// +usage=JVM memory, as Spark writes it: a number with k, m, g or t, such as 512m or 2g. Default: 512m
		// +ui:label=Memory
		// +ui:placeholder=512m
		memory: *"512m" | =~"^[0-9]+[kmgtKMGT]?$"
		// +usage=Memory beyond the JVM's for the pod, as Spark writes it, such as 384m. Default: Spark's, a tenth of memory
		// +ui:advanced
		// +ui:label=Memory Overhead
		memoryOverhead?: =~"^[0-9]+[kmgtKMGT]?$"
		// +usage=GPUs for the pod, which Spark schedules tasks on with its GPU discovery set through sparkConf
		// +ui:advanced
		// +ui:label=GPU
		gpu?: {
			// +usage=The device resource GPUs are counted as. Default: nvidia.com/gpu
			// +ui:label=Resource
			// +ui:placeholder=nvidia.com/gpu
			name: *"nvidia.com/gpu" | =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?/gpu$"
			// +usage=How many
			// +ui:label=Quantity
			quantity: int & >=1
		}
		// +usage=Environment variables, each a value or a key of a Secret in the application's namespace
		// +ui:label=Environment
		// +ui:rowKey=name
		// +ui:itemLabel=name
		env?: [...#Env]
		// +usage=Labels for the pod
		// +ui:advanced
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=Annotations for the pod
		// +ui:advanced
		// +ui:label=Annotations
		annotations?: [string]: string
		// +usage=Run the pod only on nodes with these labels
		// +ui:advanced
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the pod tolerates, so it can run on nodes kept for Spark
		// +ui:advanced
		// +ui:label=Tolerations
		tolerations?: [...#Toleration]
		// +usage=PriorityClass for the pod
		// +ui:advanced
		// +ui:label=Priority Class
		priorityClassName?: string
		// +usage=Extra JVM options, such as -XX:+UseG1GC
		// +ui:advanced
		// +ui:label=Java Options
		javaOptions?: string
	}
	#Driver: {
		#Pod

		// +usage=The service account the driver runs as, which needs to make executor pods: the spark/v1alpha1/service-account component's. Default: spark
		// +ui:label=Service Account
		serviceAccount: *"spark" | =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
	}
	#Executor: {
		#Pod

		// +usage=How many executors. Default: 1
		// +ui:label=Instances
		instances: *1 | int & >=1
		// +usage=Delete each executor pod when it ends. Default: the operator's, true; false keeps them for their logs
		// +ui:advanced
		// +ui:label=Delete on Termination
		deleteOnTermination?: bool
	}

	// What every Spark container runs as: apache/spark's own user, with nothing beyond it.
	_securityContext: {
		runAsNonRoot:             true
		runAsUser:                185
		runAsGroup:               185
		allowPrivilegeEscalation: false
		capabilities: drop: ["ALL"]
		seccompProfile: type: "RuntimeDefault"
	}

	// Keys the operator sets itself, or that would name the driver's identity, its namespace or a pod of any shape.
	_owned: ["spark.kubernetes.namespace", "spark.kubernetes.driver.pod.name", "spark.kubernetes.driver.master", "spark.master", "spark.kubernetes.driver.podTemplateFile", "spark.kubernetes.executor.podTemplateFile", "spark.kubernetes.driver.podTemplateContainerName", "spark.kubernetes.executor.podTemplateContainerName", "spark.kubernetes.driver.container.image", "spark.kubernetes.executor.container.image"]
	_ownedPrefixes: ["spark.kubernetes.authenticate.", "spark.kubernetes.driver.label.sparkoperator.k8s.io/", "spark.kubernetes.executor.label.sparkoperator.k8s.io/", "spark.kubernetes.driver.annotation.sparkoperator.k8s.io/", "spark.kubernetes.executor.annotation.sparkoperator.k8s.io/"]

	let P = parameter
	let Volumes = *P.volumes | []

	// _pod renders a driver or an executor from its parameters.
	_pod: {
		_role: "driver" | "executor"
		_p: {...}
		out: {
			cores:  _p.cores
			memory: _p.memory
			for k in ["coreRequest", "coreLimit", "memoryOverhead", "labels", "annotations", "nodeSelector", "tolerations", "priorityClassName", "javaOptions", "serviceAccount", "instances", "deleteOnTermination"] if _p[k] != _|_ {
				(k): _p[k]
			}
			if _p.gpu != _|_ {gpu: {name: _p.gpu.name, quantity: _p.gpu.quantity}}
			if _p.env != _|_ {
				env: [for e in _p.env {
					name: e.name
					if e.value != _|_ {value: e.value}
					if e.secret != _|_ {valueFrom: secretKeyRef: {name: e.secret.name, key: e.secret.key}}
				}]
			}
			let Mounts = [for v in Volumes if v.mountOn == "both" || v.mountOn == _role {
				name:      v.name
				mountPath: v.mountPath
				if v.readOnly != _|_ {readOnly: v.readOnly}
			}]
			if len(Mounts) > 0 {volumeMounts: Mounts}
			securityContext: _securityContext
		}
	}

	_spec: {
		type:         P.type
		image:        P.image
		sparkVersion: P.sparkVersion
		if P.mainClass != _|_ {mainClass: P.mainClass}
		mainApplicationFile: P.mainApplicationFile
		for k in ["arguments", "sparkConf", "hadoopConf", "sparkConfigMap", "hadoopConfigMap", "deps", "pythonVersion", "proxyUser", "imagePullPolicy", "imagePullSecrets"] if P[k] != _|_ {
			(k): P[k]
		}
		restartPolicy: P.restartPolicy
		driver: (_pod & {_role: "driver", _p: P.driver}).out
		executor: (_pod & {_role: "executor", _p: P.executor}).out
		if len(Volumes) > 0 {
			volumes: [for v in Volumes {
				name: v.name
				if v.from.secret != _|_ {secret: secretName: v.from.secret}
				if v.from.configMap != _|_ {configMap: name: v.from.configMap}
				if v.from.persistentVolumeClaim != _|_ {persistentVolumeClaim: claimName: v.from.persistentVolumeClaim}
				if v.from.newClaim != _|_ {persistentVolumeClaim: claimName: v.from.newClaim.name}
				if v.from.emptyDir != _|_ {emptyDir: v.from.emptyDir}
			}]
		}
		if P.volcano != _|_ {
			batchScheduler: "volcano"
			if P.volcano.queue != _|_ || P.volcano.priorityClassName != _|_ {
				batchSchedulerOptions: {
					if P.volcano.queue != _|_ {queue: P.volcano.queue}
					if P.volcano.priorityClassName != _|_ {priorityClassName: P.volcano.priorityClassName}
				}
			}
		}
		if P.dynamicAllocation != _|_ {dynamicAllocation: {enabled: true, P.dynamicAllocation}}
	}

	// A volume from newClaim is a PersistentVolumeClaim the component makes beside it, and deletes with it. The API
	// server refuses any change to a claim's spec but a larger size, so storageClassName, which the cluster's default
	// fills in, is rendered only where given.
	outputs: {
		for v in Volumes if v.from.newClaim != _|_ {
			"claim-\(v.from.newClaim.name)": {
				apiVersion: "v1"
				kind:       "PersistentVolumeClaim"
				metadata: name: v.from.newClaim.name
				spec: {
					accessModes: [v.from.newClaim.accessMode]
					if v.from.newClaim.storageClass != _|_ {storageClassName: v.from.newClaim.storageClass}
					resources: requests: storage: v.from.newClaim.size
				}
			}
		}
	}
	// The volumes that make a claim.
	let Made = [for v in Volumes if v.from.newClaim != _|_ {v}]

	_errs: [
		for r in ["driver", "executor"] if P[r].env != _|_ for e in P[r].env if e.value != _|_ && e.secret != _|_ {
			"\(r) env \(e.name) sets both value and secret: give one"
		},
		for conf in ["sparkConf", "hadoopConf"] if P[conf] != _|_ for k, _ in P[conf]
		let Key = [if conf == "hadoopConf" {"spark.hadoop.\(k)"}, k][0]
		if list.Contains(_owned, Key) || len([for p in _ownedPrefixes if strings.HasPrefix(Key, p) {p}]) > 0 {
			"\(conf) \(k) is the operator's to set"
		},
		for v in Volumes if len([for k in ["secret", "configMap", "persistentVolumeClaim", "newClaim", "emptyDir"] if v.from[k] != _|_ {k}]) == 0 {
			"volume \(v.name) needs from: a Secret, a ConfigMap, a PersistentVolumeClaim, a new claim or an empty directory"
		},
		for i, v in Made for w in list.Slice(Made, 0, i) if w.from.newClaim.name == v.from.newClaim.name {
			"volumes \(w.name) and \(v.name) both make claim \(v.from.newClaim.name): make it in one and name it with persistentVolumeClaim in the other"
		},
		if P.restartPolicy.type == "OnFailure" if P.restartPolicy.onFailureRetries == _|_ {
			"restartPolicy OnFailure needs onFailureRetries: without it the operator never retries a failed run"
		},
	]

	output: {
		apiVersion: "sparkoperator.k8s.io/v1beta2"
		kind:       "SparkApplication"
		metadata: name: context.name
		// Never suspend, the global nodeSelector, a TTL, mode or a pod template: KubeVela applies a custom resource as a
		// JSON merge patch, Kueue sets suspend and moves nodeSelector onto the pods, a TTL deletes a run KubeVela makes
		// again, and a pod template takes any pod at all.
		spec: _spec
	}
	errs: _errs

	parameter: {
		// +usage=The language the application is written in
		// +ui:label=Type
		type: *"Scala" | "Java" | "Python" | "R"
		// +usage=The image the driver and executors run, holding Spark and the application. Default: apache/spark:4.2.1, the Spark the operator itself runs
		// +ui:label=Image
		// +ui:placeholder=apache/spark:4.2.1
		image: *"apache/spark:4.2.1" | string
		// +usage=The Spark version in the image. Default: 4.2.1
		// +ui:label=Spark Version
		sparkVersion: *"4.2.1" | =~"^[0-9]+\\.[0-9]+(\\.[0-9]+)?$"
		// +usage=The class to run, for Scala and Java
		// +ui:label=Main Class
		// +ui:placeholder=org.apache.spark.examples.SparkPi
		mainClass?: string
		// +usage=The jar, Python file or R script to run: local:// for a path in the image, or a URL such as s3a:// or https://
		// +ui:label=Main Application File
		// +ui:placeholder=local:///opt/spark/examples/jars/spark-examples.jar
		mainApplicationFile: string
		// +usage=Arguments to the application
		// +ui:label=Arguments
		arguments?: [...string]
		// +usage=The driver, which runs the application and asks for its executors
		// +ui:label=Driver
		driver: #Driver
		// +usage=The executors, which run its tasks
		// +ui:label=Executor
		executor: #Executor
		// +usage=Volumes for the driver and executors, each a Secret, a ConfigMap, a PersistentVolumeClaim or an empty directory in the application's namespace, or a claim the component makes
		// +ui:label=Volumes
		// +ui:rowKey=name
		// +ui:itemLabel=name
		volumes?: [...{
			// +usage=Volume name, unique in the application
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Where it is mounted in the containers
			// +ui:label=Mount Path
			// +ui:placeholder=/opt/app
			mountPath: =~"^/"
			// +usage=Mount it read-only
			// +ui:label=Read Only
			readOnly?: bool
			// +usage=Which pods mount it. Default: both
			// +ui:label=Mount On
			// +ui:optionLabel=both:Driver and Executors
			// +ui:optionLabel=driver:Driver Only
			// +ui:optionLabel=executor:Executors Only
			mountOn: *"both" | "driver" | "executor"
			// +usage=What the volume holds
			// +ui:oneOf
			// +ui:label=From
			from: close({
				// +usage=A Secret's name
				// +ui:label=Secret
				secret: string
			}) | close({
				// +usage=A ConfigMap's name
				// +ui:label=ConfigMap
				configMap: string
			}) | close({
				// +usage=The name of a PersistentVolumeClaim that is already there, or that another component makes
				// +ui:label=Persistent Volume Claim
				persistentVolumeClaim: string
			}) | close({
				// +usage=A PersistentVolumeClaim the component makes and mounts, deleted with the component. Another component mounts it by naming it in persistentVolumeClaim
				// +ui:label=New Claim
				newClaim: {
					// +usage=Claim name, unique in the namespace
					// +ui:label=Name
					// +ui:placeholder=training-data
					name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
					// +usage=Storage it asks for, such as 10Gi. Once made it can only grow, and only on a StorageClass that allows expansion
					// +ui:label=Size
					// +ui:type=Memory
					size: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
					// +usage=ReadWriteOnce mounts it on one node, ReadWriteMany on many, which executors spread over nodes need, ReadOnlyMany read-only on many, ReadWriteOncePod on one pod. Fixed once made. Default: ReadWriteOnce
					// +ui:label=Access Mode
					accessMode: *"ReadWriteOnce" | "ReadWriteMany" | "ReadOnlyMany" | "ReadWriteOncePod"
					// +usage=StorageClass to provision it from. Fixed once made. Default: the cluster's default StorageClass
					// +ui:advanced
					// +ui:label=Storage Class
					storageClass?: string
				}
			}) | close({
				// +usage=An empty directory, for scratch space
				// +ui:label=Empty Directory
				emptyDir: {
					// +usage=The most it may hold, such as 10Gi
					// +ui:label=Size Limit
					// +ui:type=Memory
					sizeLimit?: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
					// +usage=Memory keeps it in RAM, counted against the pod's memory
					// +ui:label=Medium
					medium?: "Memory"
				}
			})
		}]
		// +usage=Spark properties, as --conf takes them, such as spark.eventLog.enabled. Those the operator sets itself, such as spark.kubernetes.namespace and spark.kubernetes.authenticate.*, are refused
		// +ui:label=Spark Configuration
		sparkConf?: [string]: string
		// +usage=Hadoop properties, without their spark.hadoop. prefix, such as fs.s3a.endpoint
		// +ui:advanced
		// +ui:label=Hadoop Configuration
		hadoopConf?: [string]: string
		// +usage=A ConfigMap of Spark configuration files, such as spark-defaults.conf, mounted as SPARK_CONF_DIR
		// +ui:advanced
		// +ui:label=Spark ConfigMap
		sparkConfigMap?: string
		// +usage=A ConfigMap of Hadoop configuration files, such as core-site.xml, mounted as HADOOP_CONF_DIR
		// +ui:advanced
		// +ui:label=Hadoop ConfigMap
		hadoopConfigMap?: string
		// +usage=What the application needs beyond the image, fetched before it starts
		// +ui:advanced
		// +ui:label=Dependencies
		deps?: {
			// +usage=Jars to add to the classpath, as local:// paths or URLs
			jars?: [...string]
			// +usage=Files to put in each container's working directory
			files?: [...string]
			// +usage=Python files, zips or eggs to add to the Python path
			// +ui:label=Python Files
			pyFiles?: [...string]
			// +usage=Maven coordinates of jars to fetch, groupId:artifactId:version
			packages?: [...string]
			// +usage=groupId:artifactId pairs to leave out when resolving packages
			// +ui:label=Exclude Packages
			excludePackages?: [...string]
			// +usage=More Maven repositories to fetch packages from
			repositories?: [...string]
		}
		// +usage=When the operator runs it again. Never: once, whatever happens. OnFailure: again after a failure, up to onFailureRetries times. Always: again whenever it ends
		// +ui:label=Restart Policy
		restartPolicy: {
			// +usage=When it runs again
			// +ui:label=Type
			type: *"Never" | "OnFailure" | "Always"
			// +usage=How many times to run it again after it fails
			// +ui:label=On Failure Retries
			onFailureRetries?: int & >=0
			// +usage=Seconds between those runs
			// +ui:label=On Failure Retry Interval
			onFailureRetryInterval?: int & >=1
			// +usage=How many times to submit it again when submission fails
			// +ui:label=On Submission Failure Retries
			onSubmissionFailureRetries?: int & >=0
			// +usage=Seconds between those submissions
			// +ui:label=On Submission Failure Retry Interval
			onSubmissionFailureRetryInterval?: int & >=1
		}
		// +usage=Let Spark add and remove executors as the work needs, between minExecutors and maxExecutors, in place of executor.instances. Kueue refuses an application with it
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
		// +usage=Gang-schedule the driver and executors through Volcano, so the run starts whole or not at all. Needs the addon's gangScheduling set to volcano
		// +ui:advanced
		// +ui:label=Volcano
		// +ui:requiresAddon=volcano
		volcano?: {
			// +usage=The Volcano queue to run in. Default: Volcano's default queue
			// +ui:label=Queue
			queue?: string
			// +usage=The PriorityClass of the run's PodGroup
			// +ui:label=Priority Class
			priorityClassName?: string
		}
		// +usage=The Python major version, for Python applications
		// +ui:advanced
		// +ui:label=Python Version
		pythonVersion?: "3"
		// +usage=The user to run as, through Hadoop's proxy-user, where the cluster's Hadoop services check one
		// +ui:advanced
		// +ui:label=Proxy User
		proxyUser?: string
		// +usage=When to pull the image. Default: Kubernetes', IfNotPresent unless the tag is latest
		// +ui:advanced
		// +ui:label=Image Pull Policy
		imagePullPolicy?: "Always" | "IfNotPresent" | "Never"
		// +usage=Secrets in the application's namespace holding the credentials to pull the image
		// +ui:advanced
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
	}
}
