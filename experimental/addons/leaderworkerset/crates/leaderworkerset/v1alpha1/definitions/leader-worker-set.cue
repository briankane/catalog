"leader-worker-set": {
	type:        "component"
	alias:       "Leader-Worker Set"
	description: "Groups of pods, a leader and its workers, run and replaced as one unit, such as a model served across several nodes: a group whose pod fails is recreated whole. Each pod gets LWS_LEADER_ADDRESS, LWS_GROUP_SIZE and LWS_WORKER_INDEX, and the leaders can sit behind a Service."
	attributes: {
		workload: {
			definition: {
				apiVersion: "leaderworkerset.x-k8s.io/v1"
				kind:       "LeaderWorkerSet"
			}
			type: "leaderworkersets.leaderworkerset.x-k8s.io"
		}
		status: {
			healthPolicy: #"""
				$o: *context.output | {}
				$conds: *$o.status.conditions | []
				$available: len([for c in $conds if c.type == "Available" && c.status == "True" {c}]) > 0
				$ready: *$o.status.readyReplicas | 0
				$want: *$o.spec.replicas | parameter.replicas
				$current: (*$o.status.observedGeneration | 0) >= (*$o.metadata.generation | 1)
				isHealth: $current && $ready >= $want && ($want == 0 || $available)
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$conds: *$o.status.conditions | []
				$ready: *$o.status.readyReplicas | 0
				$want: *$o.spec.replicas | parameter.replicas
				$degraded: [for c in $conds if c.type == "Degraded" && c.status == "True" {c}]
				$progressing: [for c in $conds if c.type == "Progressing" && c.status == "True" && (*c.message | "") != "" {c}]
				$size: *$o.spec.leaderWorkerTemplate.size | 1
				message: [
					if len($degraded) > 0 {"\($ready)/\($want) groups ready: \(*$degraded[0].message | $degraded[0].reason)"},
					if $o.status == _|_ {"Waiting for the LeaderWorkerSet controller to take it up"},
					if $ready < $want && len($progressing) > 0 {"\($ready)/\($want) groups ready: \($progressing[0].message)"},
					"\($ready)/\($want) groups ready, \($size) pods each",
				][0]
				"""#
			details: #"""
				replicas: *context.output.spec.replicas | parameter.replicas
				readyReplicas: *context.output.status.readyReplicas | 0
				updatedReplicas: *context.output.status.updatedReplicas | 0
				size: *context.output.spec.leaderWorkerTemplate.size | 1
				if parameter.service != _|_ {
					service: "\(context.name).\(*context.output.metadata.namespace | context.namespace).svc:\(parameter.service.port)"
				}
				"""#
		}
	}
}

template: {
	#Env: [...{
		// +usage=Variable name
		name: =~"^[-._a-zA-Z][-._a-zA-Z0-9]*$"
		// +usage=Its value
		value?: string
		// +usage=Take the value from a key of a Secret in the Application's namespace, never written into the Application
		// +ui:label=From Secret
		secret?: {
			// +usage=The Secret's name
			name: string
			// +usage=The key in it
			key: string
		}
	}]
	#Resources: {
		// +usage=What each pod is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most each pod may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}

	parameter: {
		// +usage=Pods in each group, the leader included. Default: 2
		// +ui:label=Group Size
		size: *2 | int & >=1
		// +usage=Groups to run. Default: 1
		// +ui:label=Groups
		replicas: *1 | int & >=0
		// +usage=Image every pod runs, the leader too unless leader names its own
		// +ui:label=Image
		// +ui:placeholder=vllm/vllm-openai:v0.34.0
		image: string
		// +usage=The container's command, replacing the image's entrypoint
		// +ui:label=Command
		command?: [...string]
		// +usage=Arguments to the command
		// +ui:label=Args
		args?: [...string]
		// +usage=Environment variables for every pod
		// +ui:label=Environment
		// +ui:rowKey=name
		env?: #Env
		// +usage=Ports the containers listen on
		// +ui:label=Ports
		// +ui:rowKey=port
		ports?: [...{
			// +usage=Port number
			port: int & >=1 & <=65535
			// +usage=A name for it, such as http
			name?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,15}$"
			// +usage=Protocol. Default: TCP
			protocol: *"TCP" | "UDP" | "SCTP"
		}]
		// +usage=A Service in front of the leaders, named for the component, for clients that talk to a group through its leader
		// +ui:label=Leader Service
		service?: {
			// +usage=Port the Service listens on
			port: int & >=1 & <=65535
			// +usage=The leaders' port it forwards to. Default: port
			// +ui:label=Target Port
			targetPort?: int & >=1 & <=65535
		}
		// +usage=CPU and memory for each pod
		// +ui:label=Resources
		resources?: #Resources
		// +usage=NVIDIA GPUs for each pod, as nvidia.com/gpu limits. Needs a device plugin, such as the nvidia-gpu-operator addon
		// +ui:label=GPUs
		gpus?: int & >=1
		// +usage=Memory for /dev/shm in each pod, which multi-node inference engines use between processes, such as 1Gi
		// +ui:label=Shared Memory
		// +ui:type=Memory
		sharedMemory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=What the leader runs differently from the workers. Default: the same as the workers
		// +ui:label=Leader
		leader?: {
			// +usage=The leader's image
			// +ui:label=Image
			image?: string
			// +usage=The leader's command
			// +ui:label=Command
			command?: [...string]
			// +usage=The leader's arguments
			// +ui:label=Args
			args?: [...string]
			// +usage=Environment variables for the leader, in place of env
			// +ui:label=Environment
			// +ui:rowKey=name
			env?: #Env
			// +usage=CPU and memory for the leader, in place of resources
			// +ui:label=Resources
			resources?: #Resources
		}
		// +usage=When the workers start: LeaderCreated (with the leader, the default) or LeaderReady (once the leader is ready)
		// +ui:label=Startup Policy
		// +ui:optionLabel=LeaderCreated:With the leader
		// +ui:optionLabel=LeaderReady:Once the leader is ready
		startupPolicy: *"LeaderCreated" | "LeaderReady"
		// +usage=What a failed pod does to its group: RecreateGroupOnPodRestart (the default) replaces the whole group, RecreateGroupAfterStart does so only once every pod has started, None restarts the pod alone
		// +ui:label=Restart Policy
		// +ui:optionLabel=RecreateGroupOnPodRestart:Recreate the group
		// +ui:optionLabel=RecreateGroupAfterStart:Recreate the group once started
		// +ui:optionLabel=None:Restart the pod alone
		restartPolicy: *"RecreateGroupOnPodRestart" | "RecreateGroupAfterStart" | "None"
		// +usage=Most times a group is recreated before LeaderWorkerSet stops and keeps its pods for a look; annotate the leader pod leaderworkerset.sigs.k8s.io/recover=true to carry on. Default: no limit
		// +ui:advanced
		// +ui:label=Max Group Restarts
		maxGroupRestarts?: int & >=0
		// +usage=How a change to the pods rolls out, group by group
		// +ui:advanced
		// +ui:label=Rollout
		rollout?: {
			// +usage=Groups that may be unavailable at once, a number or a percentage such as 25%. Default: 1
			// +ui:label=Max Unavailable
			maxUnavailable?: int & >=0 | =~"^[0-9]+%$"
			// +usage=Extra groups made during the rollout, a number or a percentage. Default: 0
			// +ui:label=Max Surge
			maxSurge?: int & >=0 | =~"^[0-9]+%$"
			// +usage=Groups with an index below this keep the old pods, for a staged rollout. Default: 0
			// +ui:label=Partition
			partition?: int & >=0
		}
		// +usage=Split each group into subgroups of this many pods, such as one per node of a multi-host accelerator slice
		// +ui:advanced
		// +ui:label=Subgroups
		subGroup?: {
			// +usage=Pods in each subgroup. The group size must divide by it, or the size less the leader must
			// +ui:label=Size
			size: int & >=1
			// +usage=LeaderWorker counts the leader in the first subgroup; LeaderExcluded puts it in none
			// +ui:label=Policy
			// +ui:optionLabel=LeaderWorker:Leader in the first subgroup
			// +ui:optionLabel=LeaderExcluded:Leader in none
			policy: *"LeaderWorker" | "LeaderExcluded"
		}
		// +usage=Run the pods only on nodes with these labels
		// +ui:advanced
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the pods tolerate
		// +ui:advanced
		// +ui:label=Tolerations
		tolerations?: [...{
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
		}]
		// +usage=ServiceAccount the pods run as. Default: the namespace's default
		// +ui:advanced
		// +ui:label=Service Account
		serviceAccountName?: string
		// +usage=Secrets in the Application's namespace holding the credentials to pull the images
		// +ui:advanced
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
	}

	let SG = parameter.subGroup
	errs: [
		if SG != _|_ if SG.size > parameter.size {
			"subGroup.size \(SG.size) is bigger than the group, size \(parameter.size)"
		},
		if SG != _|_ if SG.size <= parameter.size if SG.policy == "LeaderWorker" if mod(parameter.size, SG.size) != 0 && mod(parameter.size-1, SG.size) != 0 {
			"subGroup.size \(SG.size) divides neither the group size \(parameter.size) nor the \(parameter.size-1) workers: LeaderWorkerSet needs one or the other"
		},
		if SG != _|_ if SG.size <= parameter.size if SG.policy == "LeaderExcluded" if mod(parameter.size-1, SG.size) != 0 {
			"subGroup.size \(SG.size) doesn't divide the \(parameter.size-1) workers, which policy LeaderExcluded splits without the leader"
		},
		if parameter.maxGroupRestarts != _|_ if parameter.restartPolicy == "None" {
			"maxGroupRestarts limits group recreation, which restartPolicy None never does: leave it out or pick a policy that recreates groups"
		},
	]

	// #Container is a pod's one container, from in: the workers' fields, or the leader's over them.
	#Container: {
		in: {
			image: string
			command?: [...string]
			args?: [...string]
			env?:       #Env
			resources?: #Resources
		}
		let I = in
		out: {
			name:  "main"
			image: I.image
			if I.command != _|_ {command: I.command}
			if I.args != _|_ {args: I.args}
			if I.env != _|_ {
				env: [for e in I.env {
					name: e.name
					if e.secret != _|_ {valueFrom: secretKeyRef: {name: e.secret.name, key: e.secret.key}}
					if e.secret == _|_ if e.value != _|_ {value: e.value}
				}]
			}
			if parameter.ports != _|_ {
				ports: [for p in parameter.ports {
					containerPort: p.port
					protocol:      p.protocol
					if p.name != _|_ {name: p.name}
				}]
			}
			if I.resources != _|_ || parameter.gpus != _|_ {
				resources: {
					if I.resources != _|_ if I.resources.requests != _|_ {requests: {for k, v in I.resources.requests {(k): v}}}
					if (I.resources != _|_ && I.resources.limits != _|_) || parameter.gpus != _|_ {
						limits: {
							if I.resources != _|_ if I.resources.limits != _|_ for k, v in I.resources.limits {(k): v}
							if parameter.gpus != _|_ {"nvidia.com/gpu": parameter.gpus}
						}
					}
				}
			}
			if parameter.sharedMemory != _|_ {
				volumeMounts: [{name: "dshm", mountPath: "/dev/shm"}]
			}
		}
	}

	// #Pod is a pod spec around one container, with what every pod of the set shares.
	#Pod: {
		container: {...}
		let C = container
		out: {
			if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
			if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
			if parameter.serviceAccountName != _|_ {serviceAccountName: parameter.serviceAccountName}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for n in parameter.imagePullSecrets {name: n}]}
			containers: [C]
			if parameter.sharedMemory != _|_ {
				volumes: [{name: "dshm", emptyDir: {medium: "Memory", sizeLimit: parameter.sharedMemory}}]
			}
		}
	}

	let Worker = (#Container & {in: {
		image: parameter.image
		if parameter.command != _|_ {command: parameter.command}
		if parameter.args != _|_ {args: parameter.args}
		if parameter.env != _|_ {env: parameter.env}
		if parameter.resources != _|_ {resources: parameter.resources}
	}}).out
	let L = parameter.leader

	output: {
		apiVersion: "leaderworkerset.x-k8s.io/v1"
		kind:       "LeaderWorkerSet"
		metadata: name: context.name
		spec: {
			replicas:      parameter.replicas
			startupPolicy: parameter.startupPolicy
			leaderWorkerTemplate: {
				size:          parameter.size
				restartPolicy: parameter.restartPolicy
				if parameter.maxGroupRestarts != _|_ {maxGroupRestarts: parameter.maxGroupRestarts}
				if SG != _|_ {
					subGroupPolicy: {subGroupSize: SG.size, subGroupPolicyType: SG.policy}
				}
				if L != _|_ {
					leaderTemplate: spec: (#Pod & {container: (#Container & {in: {
						image: [if L.image != _|_ {L.image}, parameter.image][0]
						if L.command != _|_ {command: L.command}
						if L.command == _|_ if parameter.command != _|_ {command: parameter.command}
						if L.args != _|_ {args: L.args}
						if L.args == _|_ if parameter.args != _|_ {args: parameter.args}
						if L.env != _|_ {env: L.env}
						if L.env == _|_ if parameter.env != _|_ {env: parameter.env}
						if L.resources != _|_ {resources: L.resources}
						if L.resources == _|_ if parameter.resources != _|_ {resources: parameter.resources}
					}}).out}).out
				}
				workerTemplate: spec: (#Pod & {container: Worker}).out
			}
			if parameter.rollout != _|_ {
				rolloutStrategy: {
					type: "RollingUpdate"
					rollingUpdateConfiguration: {
						if parameter.rollout.maxUnavailable != _|_ {maxUnavailable: parameter.rollout.maxUnavailable}
						if parameter.rollout.maxSurge != _|_ {maxSurge: parameter.rollout.maxSurge}
						if parameter.rollout.partition != _|_ {partition: parameter.rollout.partition}
					}
				}
			}
		}
	}

	if parameter.service != _|_ {
		outputs: service: {
			apiVersion: "v1"
			kind:       "Service"
			metadata: name: context.name
			spec: {
				selector: {
					"leaderworkerset.sigs.k8s.io/name":         context.name
					"leaderworkerset.sigs.k8s.io/worker-index": "0"
				}
				ports: [{
					port:       parameter.service.port
					targetPort: [if parameter.service.targetPort != _|_ {parameter.service.targetPort}, parameter.service.port][0]
					protocol:   "TCP"
				}]
			}
		}
	}
}
