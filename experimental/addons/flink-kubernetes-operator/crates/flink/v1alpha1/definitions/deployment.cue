import (
	"regexp"
	"strings"
)

deployment: {
	type:        "component"
	alias:       "Flink Deployment"
	description: "An Apache Flink cluster run by the Flink Kubernetes Operator: an application cluster running one job from its jar, or a session cluster that session jobs are submitted to. It has its own service account to run as, and reports the job's state as its health."
	attributes: {
		workload: {
			definition: {
				apiVersion: "flink.apache.org/v1beta1"
				kind:       "FlinkDeployment"
			}
			type: "flinkdeployments.flink.apache.org"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				_behind: (*_s.observedGeneration | 0) < (*context.output.metadata.generation | 0)
				_life: *_s.lifecycleState | ""
				_job: *_s.jobStatus.state | ""
				_session: context.output.spec.job == _|_
				isHealth: !_behind && _life != "" && [
					if _life == "FAILED" || _life == "ROLLED_BACK" || _job == "FAILED" {false},
					if _session {(*_s.jobManagerDeploymentStatus | "") == "READY"},
					if _life == "SUSPENDED" || _job == "FINISHED" {true},
					_job == "RUNNING" && (_life == "STABLE" || _life == "DEPLOYED"),
				][0]
				"""#
			customStatus: #"""
				import (
					"regexp"
					"strings"
				)

				_s: *context.output.status | {}
				_behind: (*_s.observedGeneration | 0) < (*context.output.metadata.generation | 0)
				_life: *_s.lifecycleState | ""
				_job: *_s.jobStatus.state | ""
				_jm: *_s.jobManagerDeploymentStatus | ""
				_session: context.output.spec.job == _|_
				_err: *_s.error | ""
				_why: [if _err =~ "\"message\":\"" {regexp.FindSubmatch("\"message\":\"((?:[^\"\\\\]|\\\\.)*)\"", _err)[1]}, _err][0]
				_flink: [if _s.clusterInfo != _|_ if _s.clusterInfo["flink-version"] != _|_ {_s.clusterInfo["flink-version"]}, strings.Replace(strings.TrimPrefix(context.output.spec.flinkVersion, "v"), "_", ".", -1)][0]
				message: [
					// The operator leaves a change it can't apply unobserved, with its error.
					if _behind if _err != "" {"Change not applied: \(_why)"},
					if _behind || _life == "" {"Waiting for the operator"},
					if _life == "ROLLED_BACK" {"Rolled back: \(_why)"},
					if _life == "FAILED" || _job == "FAILED" {"Failed: \(_why)"},
					if _session if _jm == "READY" {"Session cluster ready"},
					if _session {"JobManager \([if _jm != "" {_jm}, "starting"][0])"},
					if _life == "SUSPENDED" {"Suspended"},
					if _job == "FINISHED" {"Finished"},
					if _life == "UPGRADING" {"Upgrading"},
					if _life == "ROLLING_BACK" {"Rolling back"},
					if _job == "RUNNING" if _life == "STABLE" || _life == "DEPLOYED" {"Running, parallelism \(*context.output.spec.job.parallelism | 1), Flink \(_flink)"},
					if _job != "" {"Job \(_job)"},
					"JobManager \([if _jm != "" {_jm}, "starting"][0])",
				][0]
				"""#
			details: #"""
				$s: *context.output.status | {}
				if $s.lifecycleState != _|_ {lifecycle: $s.lifecycleState}
				if $s.jobStatus.state != _|_ {jobState: $s.jobStatus.state}
				if $s.jobStatus.jobId != _|_ {jobId: $s.jobStatus.jobId}
				if $s.jobManagerDeploymentStatus != _|_ {jobManager: $s.jobManagerDeploymentStatus}
				if $s.jobStatus.upgradeSavepointPath != _|_ {savepoint: $s.jobStatus.upgradeSavepointPath}
				rest: "\(context.output.metadata.name)-rest.\(context.output.metadata.namespace).svc:8081"
				"""#
		}
	}
}

template: {
	let Name = context.name
	let Account = [if parameter.serviceAccount != _|_ {parameter.serviceAccount}, "\(Name)-flink"][0]
	let Job = parameter.mode == "application"

	// Checkpoints and savepoints under both key names: Flink 1.19 and earlier read the state.* keys, Flink 2 the
	// execution.checkpointing.* keys, and 1.20 either. Each version ignores the other's.
	_conf: {
		"taskmanager.numberOfTaskSlots": "\(parameter.taskManager.slots)"
		if parameter.checkpoints != _|_ {
			"state.checkpoints.dir":       parameter.checkpoints.dir
			"execution.checkpointing.dir": parameter.checkpoints.dir
			if parameter.checkpoints.interval != _|_ {"execution.checkpointing.interval": parameter.checkpoints.interval}
		}
		if parameter.savepointsDir != _|_ {
			"state.savepoints.dir":                   parameter.savepointsDir
			"execution.checkpointing.savepoint-dir": parameter.savepointsDir
		}
		if parameter.highAvailability if parameter.checkpoints != _|_ {
			"high-availability.type":       "kubernetes"
			"high-availability.storageDir": "\(strings.TrimSuffix(parameter.checkpoints.dir, "/"))/ha"
		}
		if parameter.autoscaler != _|_ {
			"job.autoscaler.enabled": "\(parameter.autoscaler.enabled)"
			if parameter.autoscaler.targetUtilization != _|_ {"job.autoscaler.utilization.target": "\(parameter.autoscaler.targetUtilization)"}
		}
		if parameter.monitoring {
			"metrics.reporter.prom.factory.class": "org.apache.flink.metrics.prometheus.PrometheusReporterFactory"
			"metrics.reporter.prom.port":          "9249"
		}
		if parameter.env != _|_ for e in parameter.env {
			"containerized.master.env.\(e.name)":      e.value
			"containerized.taskmanager.env.\(e.name)": e.value
		}
	}
	let User = *parameter.flinkConfiguration | {}

	let Volcano = {
		if parameter.volcanoQueue != _|_ {
			metadata: annotations: "scheduling.volcano.sh/queue-name": parameter.volcanoQueue
			spec: schedulerName: "volcano"
		}
	}
	let Pod = [
		if parameter.podTemplate != _|_ {parameter.podTemplate & Volcano},
		if parameter.volcanoQueue != _|_ {Volcano},
	]

	output: {
		apiVersion: "flink.apache.org/v1beta1"
		kind:       "FlinkDeployment"
		metadata: {
			name:      Name
			namespace: context.namespace
		}
		spec: {
			image:          parameter.image
			flinkVersion:   parameter.flinkVersion
			serviceAccount: Account
			flinkConfiguration: {
				for k, v in _conf if User[k] == _|_ {(k): v}
				for k, v in User {(k): v}
			}
			jobManager: {
				replicas: parameter.jobManager.replicas
				resource: {cpu: parameter.jobManager.cpu, memory: parameter.jobManager.memory}
			}
			taskManager: {
				if parameter.taskManager.replicas != _|_ {replicas: parameter.taskManager.replicas}
				resource: {cpu: parameter.taskManager.cpu, memory: parameter.taskManager.memory}
			}
			if Job {
				job: {
					jarURI:      parameter.job.jarURI
					parallelism: parameter.job.parallelism
					upgradeMode: parameter.job.upgradeMode
					state:       parameter.job.state
					for k in ["entryClass", "args", "initialSavepointPath", "allowNonRestoredState"] if parameter.job[k] != _|_ {(k): parameter.job[k]}
				}
			}
			if len(Pod) > 0 {podTemplate: Pod[0]}
			if parameter.ingress != _|_ {ingress: parameter.ingress}
			if parameter.restartNonce != _|_ {restartNonce: parameter.restartNonce}
		}
	}

	// What a JobManager needs in its namespace, as the operator's chart grants its own flink account: it makes the
	// TaskManager pods and, with high availability, keeps its leader in ConfigMaps.
	if parameter.serviceAccount == _|_ {
		outputs: {
			"service-account": {
				apiVersion: "v1"
				kind:       "ServiceAccount"
				metadata: {name: Account, namespace: context.namespace}
			}
			role: {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: Account, namespace: context.namespace}
				rules: [
					{apiGroups: [""], resources: ["pods", "configmaps"], verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]},
					{apiGroups: ["apps"], resources: ["deployments", "deployments/finalizers"], verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]},
				]
			}
			"role-binding": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: Account, namespace: context.namespace}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: Account}
				subjects: [{kind: "ServiceAccount", name: Account, namespace: context.namespace}]
			}
		}
	}
	if parameter.monitoring {
		outputs: "pod-monitor": {
			apiVersion: "monitoring.coreos.com/v1"
			kind:       "PodMonitor"
			metadata: {name: Name, namespace: context.namespace}
			spec: {
				// The labels the operator puts on every pod of a native cluster.
				selector: matchLabels: {app: Name, type: "flink-native-kubernetes"}
				podMetricsEndpoints: [{portNumber: 9249}]
			}
		}
	}

	// The image's Flink, read from an official flink:X.Y tag, at any registry.
	let Official = parameter.image =~ "^(.*/)?flink:[0-9]+\\.[0-9]+"
	let Tag = [if Official {regexp.FindSubmatch("^(?:.*/)?flink:([0-9]+)\\.([0-9]+)", parameter.image)}, ["", "", ""]][0]
	let ImageFlink = [if Official {"v\(Tag[1])_\(Tag[2])"}, ""][0]
	let Mode = [if Job {parameter.job.upgradeMode}, ""][0]
	errs: [
		if !Job if parameter.job != _|_ {"job is for application mode: a session cluster runs the jobs session-job components submit"},
		if ImageFlink != "" if ImageFlink != parameter.flinkVersion {
			"image \(parameter.image) runs Flink \(Tag[1]).\(Tag[2]), and flinkVersion is \(parameter.flinkVersion): set them alike"
		},
		if parameter.highAvailability if parameter.checkpoints == _|_ {
			"highAvailability needs checkpoints.dir, beside which it keeps the JobManager's metadata"
		},
		if Mode == "savepoint" if parameter.savepointsDir == _|_ {
			"upgradeMode savepoint needs savepointsDir, where the operator writes the savepoint it upgrades from"
		},
		// The operator's webhook wants a checkpoint directory for any upgrade that keeps state.
		if Mode == "savepoint" if parameter.checkpoints == _|_ {
			"upgradeMode savepoint needs checkpoints.dir as well, which the operator requires for any upgrade that keeps state"
		},
		if Mode == "last-state" if parameter.checkpoints == _|_ || !parameter.highAvailability {
			"upgradeMode last-state needs checkpoints.dir and highAvailability, which keep the job's latest checkpoint for the upgrade"
		},
	]

	parameter: {
		// +usage=The kind of cluster: application runs one job, from job, in a cluster of its own; session starts a cluster that session-job components submit jobs to
		// +ui:label=Mode
		// +ui:optionLabel=application:Application
		// +ui:optionLabel=session:Session
		mode: *"application" | "session"
		// +usage=Flink image the JobManager and TaskManagers run, with the job's jar in it for a local:// jarURI. Default: flink:1.20
		// +ui:label=Image
		// +ui:placeholder=flink:1.20
		image: *"flink:1.20" | string
		// +usage=The image's Flink version. An official flink:X.Y image must name the same one. 1.15 to 1.18 still run but are deprecated by the operator; Default: v1_20
		// +ui:label=Flink Version
		// +ui:optionLabel=v1_15:Flink 1.15
		// +ui:optionLabel=v1_16:Flink 1.16
		// +ui:optionLabel=v1_17:Flink 1.17
		// +ui:optionLabel=v1_18:Flink 1.18
		// +ui:optionLabel=v1_19:Flink 1.19
		// +ui:optionLabel=v1_20:Flink 1.20
		// +ui:optionLabel=v2_0:Flink 2.0
		// +ui:optionLabel=v2_1:Flink 2.1
		// +ui:optionLabel=v2_2:Flink 2.2
		// +ui:optionLabel=v2_3:Flink 2.3
		// +ui:optionLabel=v2_4:Flink 2.4
		flinkVersion: *"v1_20" | "v1_15" | "v1_16" | "v1_17" | "v1_18" | "v1_19" | "v2_0" | "v2_1" | "v2_2" | "v2_3" | "v2_4"
		if mode == "application" {
			// +usage=The job the cluster runs
			// +ui:label=Job
			job: {
				// +usage=The job's jar: local:// for one in the image, or an http(s):// or s3:// URL the operator fetches
				// +ui:label=Jar URI
				// +ui:placeholder=local:///opt/flink/examples/streaming/StateMachineExample.jar
				jarURI: =~"^(local|https?|s3|s3a|gs|abfss?|hdfs|file)://"
				// +usage=The job's main class, where the jar's manifest names none
				// +ui:label=Entry Class
				// +ui:placeholder=org.example.Main
				entryClass?: string
				// +usage=Arguments to the job's main method
				// +ui:label=Arguments
				args?: [...string]
				// +usage=How many parallel instances each of the job's operators runs. Default: 1
				// +ui:label=Parallelism
				parallelism: *1 | int & >=1
				// +usage=How a change to the job reaches it: stateless starts it again empty, savepoint takes a savepoint and starts from it (needs savepointsDir), last-state starts from the latest checkpoint (needs checkpoints.dir and highAvailability)
				// +ui:label=Upgrade Mode
				// +ui:optionLabel=stateless:Stateless
				// +ui:optionLabel=savepoint:Savepoint
				// +ui:optionLabel=last-state:Last State
				upgradeMode: *"stateless" | "savepoint" | "last-state"
				// +usage=Whether the job runs: running, or suspended to stop it and its cluster, keeping its state for a later start as upgradeMode keeps it
				// +ui:label=State
				// +ui:optionLabel=running:Running
				// +ui:optionLabel=suspended:Suspended
				state: *"running" | "suspended"
				// +usage=A savepoint or checkpoint to start the job from the first time, such as one a snapshot step took
				// +ui:advanced
				// +ui:label=Initial Savepoint Path
				// +ui:placeholder=s3://flink/savepoints/savepoint-1
				initialSavepointPath?: string
				// +usage=Start from a savepoint holding state no operator of the job claims, dropping that state
				// +ui:advanced
				// +ui:label=Allow Non-Restored State
				allowNonRestoredState?: bool
			}
		}
		// +usage=The JobManager, which schedules the job
		// +ui:label=Job Manager
		jobManager: {
			// +usage=JobManagers; more than one needs highAvailability. Default: 1
			// +ui:label=Replicas
			replicas: *1 | int & >=1
			// +usage=CPU cores each JobManager asks for. Default: 1
			// +ui:label=CPU
			cpu: *1 | number & >0
			// +usage=Memory each JobManager has, in Flink's units: a number and m or g, such as 1024m or 2g. Default: 1024m
			// +ui:label=Memory
			// +ui:placeholder=1024m
			memory: *"1024m" | =~"^[0-9]+(\\.[0-9]+)?(b|k|kb|m|mb|g|gb|t|tb)$"
		}
		// +usage=The TaskManagers, which run the job's work
		// +ui:label=Task Manager
		taskManager: {
			// +usage=TaskManagers. Leave empty for as many as the job's parallelism needs, its slots each
			// +ui:label=Replicas
			replicas?: int & >=1
			// +usage=CPU cores each TaskManager asks for. Default: 1
			// +ui:label=CPU
			cpu: *1 | number & >0
			// +usage=Memory each TaskManager has, in Flink's units: a number and m or g, such as 1024m or 2g. Default: 1024m
			// +ui:label=Memory
			// +ui:placeholder=1024m
			memory: *"1024m" | =~"^[0-9]+(\\.[0-9]+)?(b|k|kb|m|mb|g|gb|t|tb)$"
			// +usage=Task slots each TaskManager offers, so parallel instances it can run. Default: 1
			// +ui:label=Slots
			slots: *1 | int & >=1
		}
		// +usage=Where the job keeps its checkpoints, so it recovers its state after a failure
		// +ui:label=Checkpoints
		checkpoints?: {
			// +usage=A directory every JobManager and TaskManager can reach, such as an object store path
			// +ui:label=Directory
			// +ui:placeholder=s3://flink/checkpoints
			dir: string
			// +usage=How often to checkpoint, such as 30s or 5 min. Default: never, unless the job's code sets it
			// +ui:label=Interval
			// +ui:placeholder=30s
			interval?: string
		}
		// +usage=Where savepoints go by default, such as those the operator takes for upgradeMode savepoint and snapshot steps
		// +ui:label=Savepoints Directory
		// +ui:placeholder=s3://flink/savepoints
		savepointsDir?: string
		// +usage=Keep the JobManager's leader and the job's latest checkpoint in Kubernetes, beside checkpoints.dir under ha, so a JobManager that dies picks up where it left off. Needs checkpoints
		// +ui:label=High Availability
		highAvailability: *false | bool
		// +usage=Have the operator's autoscaler change each operator's parallelism with its load
		// +ui:advanced
		// +ui:label=Autoscaler
		autoscaler?: {
			// +usage=Turn the autoscaler on
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=How busy the autoscaler keeps each operator, between 0 and 1. Default: the operator's, 0.7
			// +ui:label=Target Utilization
			targetUtilization?: number & >0 & <=1
		}
		// +usage=Flink configuration, over what the parameters above set
		// +ui:advanced
		// +ui:label=Flink Configuration
		flinkConfiguration?: [string]: string
		// +usage=Environment variables for the JobManager and TaskManagers
		// +ui:advanced
		// +ui:label=Environment
		// +ui:rowKey=name
		// +ui:itemLabel=name
		env?: [...{
			// +usage=The variable's name
			name: =~"^[A-Za-z_][A-Za-z0-9_]*$"
			// +usage=Its value. For a secret, mount a Secret through podTemplate instead
			value: string
		}]
		// +usage=A service account of your own for the cluster to run as, with what a JobManager needs. Leave empty for one the definition makes, named after the component
		// +ui:advanced
		// +ui:label=Service Account
		serviceAccount?: string
		// +usage=An Ingress to the Flink web UI, made by the operator
		// +ui:advanced
		// +ui:label=Ingress
		ingress?: {
			// +usage=The Ingress host and path, where {{name}} and {{namespace}} are the deployment's
			// +ui:label=Template
			// +ui:placeholder=flink.example.com/{{namespace}}/{{name}}(/|$)(.*)
			template: string
			// +usage=The IngressClass to use
			// +ui:label=Class Name
			className?: string
		}
		// +usage=Change it to restart the job, as its upgradeMode upgrades it
		// +ui:advanced
		// +ui:label=Restart Nonce
		restartNonce?: int
		// +usage=Serve Flink's metrics on port 9249 to Prometheus, through a PodMonitor the prometheus addon picks up
		// +ui:label=Monitoring
		// +ui:requiresAddon=prometheus
		monitoring: *false | bool
		// +usage=Have Volcano schedule the JobManager and TaskManager pods, in this queue. Each pod is queued on its own: Flink has no Volcano integration, so this isn't gang scheduling
		// +ui:advanced
		// +ui:label=Volcano Queue
		// +ui:requiresAddon=volcano
		volcanoQueue?: string
		// +usage=A pod template the operator merges into the JobManager and TaskManager pods: volumes, sidecars, security contexts. Name the main container flink-main-container
		// +ui:advanced
		// +ui:label=Pod Template
		// +ui:type=YAML
		podTemplate?: {...}
	}
}
