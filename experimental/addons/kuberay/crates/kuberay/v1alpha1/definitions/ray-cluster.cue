import "list"

"ray-cluster": {
	type:        "component"
	description: "A Ray cluster: a head and groups of workers, for interactive work, Ray clients and jobs submitted to it, scaled by Ray's autoscaler if asked."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ray.io/v1"
				kind:       "RayCluster"
			}
			type: "rayclusters.ray.io"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				_true: {for c in *_s.conditions | [] if c.status == "True" {(c.type): true}}
				_hasConds: len(*_s.conditions | []) > 0
				_state: *_s.state | ""
				_ready: (_true.HeadPodReady != _|_ && _true.RayClusterProvisioned != _|_) || (!_hasConds && _state == "ready")
				isHealth: _ready && _true.ReplicaFailure == _|_ && _true.RayClusterSuspended == _|_ && _state != "suspended"
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_conds: {for c in *_s.conditions | [] {(c.type): c}}
				_true: {for c in *_s.conditions | [] if c.status == "True" {(c.type): *c.message | c.type}}
				_hasConds: len(*_s.conditions | []) > 0
				_state: *_s.state | ""
				_ready: (_true.HeadPodReady != _|_ && _true.RayClusterProvisioned != _|_) || (!_hasConds && _state == "ready")
				_desired: *_s.desiredWorkerReplicas | 0
				_up: *_s.readyWorkerReplicas | 0
				_ws: [if _up == 1 {"worker"}, "workers"][0]
				_auto: (*context.output.spec.enableInTreeAutoscaling | false) == true
				_workers: [
					if _auto {"\(_up) \(_ws) (\(*_s.minWorkerReplicas | 0) to \(*_s.maxWorkerReplicas | 0))"},
					if _desired == 0 {"head only"},
					"\(_up) of \(_desired) workers",
				][0]
				_cpu: [if _s.desiredCPU != _|_ {", \(_s.desiredCPU) CPU"}, ""][0]
				_gpu: [if _s.desiredGPU != _|_ if "\(_s.desiredGPU)" != "0" {", \(_s.desiredGPU) GPU"}, ""][0]
				_head: *_conds.HeadPodReady | {status: "Unknown"}
				message: [
					if context.output.status == _|_ {"Waiting for KubeRay"},
					if _true.ReplicaFailure != _|_ {"Failed: \(_true.ReplicaFailure)"},
					if _true.RayClusterSuspended != _|_ || _state == "suspended" {"Suspended (a Kueue queue, or idle)"},
					if _true.RayClusterSuspending != _|_ {"Suspending"},
					if _ready {"Ready: \(_workers)\(_cpu)\(_gpu)"},
					if _conds.HeadPodReady != _|_ if _head.status != "True" {"Starting: head not ready (\(*_head.reason | "pending"))"},
					"Starting: \(_up) of \(_desired) workers ready",
				][0]
				"""#
			details: #"""
				$s: *context.output.status | {}
				$true: {for c in *$s.conditions | [] if c.status == "True" {(c.type): true}}
				$hasConds: len(*$s.conditions | []) > 0
				$st: *$s.state | ""
				$ready: ($true.HeadPodReady != _|_ && $true.RayClusterProvisioned != _|_) || (!$hasConds && $st == "ready")
				state: [
					if context.output.status == _|_ {"Waiting"},
					if $true.ReplicaFailure != _|_ {"Failed"},
					if $true.RayClusterSuspended != _|_ || $st == "suspended" {"Suspended"},
					if $true.RayClusterSuspending != _|_ {"Suspending"},
					if $ready {"Ready"},
					"Starting",
				][0]
				if $s.desiredWorkerReplicas != _|_ {workers: "\(*$s.readyWorkerReplicas | 0) of \($s.desiredWorkerReplicas) ready"}
				if $s.desiredCPU != _|_ {cpu: "\($s.desiredCPU)"}
				if $s.desiredMemory != _|_ {memory: "\($s.desiredMemory)"}
				if $s.desiredGPU != _|_ if "\($s.desiredGPU)" != "0" {gpu: "\($s.desiredGPU)"}
				if $s.head.serviceName != _|_ {
					headService: $s.head.serviceName
					dashboard:   "\($s.head.serviceName):8265"
				}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "ray.io/v1"
		kind:       "RayCluster"
		metadata: {
			name: context.name
			if _c.volcanoQueue != _|_ {labels: _labels}
		}
		spec: _spec
	}

	// The cluster's settings, and where they sit in the parameters, for the refusals to name.
	_c:  parameter
	_at: ""

	// Every Ray pod carries the component's and the Application's names, which pod monitors select by.
	_podLabels: {"app.oam.dev/component": context.name, "app.oam.dev/name": context.appName}
	_groups: *_c.workerGroups | []
	_vols: *_c.volumes | []
	_env: [for e in *_c.env | [] {
		name: e.name
		if e.value != _|_ {value: e.value}
		if e.secret != _|_ {valueFrom: secretKeyRef: {name: e.secret.name, key: e.secret.key}}
	}]
	// Each group's maxReplicas, its replicas where none is given.
	_max: [for g in _groups {[if g.maxReplicas != _|_ {g.maxReplicas}, g.replicas][0]}]

	// _container is a Ray container named _name with the resources _res.
	_container: {
		_name: string
		_res: {...}
		out: {
			name:      _name
			image:     _c.image
			resources: _res
			if len(_env) > 0 {env: _env}
			if len(_vols) > 0 {
				volumeMounts: [for v in _vols {
					name:      v.name
					mountPath: v.mountPath
					if v.readOnly {readOnly: true}
				}]
			}
		}
	}
	// KubeRay adds its own head ports (GCS, dashboard, client, metrics, Serve) only to a head with none, so the head
	// names them all, beside the autoscaler's and the dashboard's metrics that KubeRay's Grafana dashboards read.
	_headPorts: [
		{name: "gcs-server", containerPort: 6379, protocol: "TCP"},
		{name: "dashboard", containerPort: 8265, protocol: "TCP"},
		{name: "client", containerPort: 10001, protocol: "TCP"},
		{name: "metrics", containerPort: 8080, protocol: "TCP"},
		{name: "as-metrics", containerPort: 44217, protocol: "TCP"},
		{name: "dash-metrics", containerPort: 44227, protocol: "TCP"},
		{name: "serve", containerPort: 8000, protocol: "TCP"},
	]
	// _pod is a Ray pod spec around the container _main.
	_pod: {
		_main: {...}
		out: {
			containers: [_main]
			if len(_vols) > 0 {
				volumes: [for v in _vols {
					name: v.name
					if v.claim != _|_ {persistentVolumeClaim: claimName: v.claim}
					if v.newClaim != _|_ {persistentVolumeClaim: claimName: v.newClaim.name}
					if v.configMap != _|_ {configMap: name: v.configMap}
					if v.secret != _|_ {secret: secretName: v.secret}
				}]
			}
			if _c.imagePullSecrets != _|_ {imagePullSecrets: [for n in _c.imagePullSecrets {name: n}]}
			if _c.serviceAccountName != _|_ {serviceAccountName: _c.serviceAccountName}
		}
	}

	// A volume's newClaim is a PersistentVolumeClaim the component makes beside the cluster, and deletes with it. The API
	// server refuses any change to a claim's spec but a larger size, so storageClassName, which the cluster's default
	// fills in, is rendered only where given.
	outputs: {
		for v in _vols if v.newClaim != _|_ {
			"claim-\(v.newClaim.name)": {
				apiVersion: "v1"
				kind:       "PersistentVolumeClaim"
				metadata: name: v.newClaim.name
				spec: {
					accessModes: [v.newClaim.accessMode]
					if v.newClaim.storageClass != _|_ {storageClassName: v.newClaim.storageClass}
					resources: requests: storage: v.newClaim.size
				}
			}
		}
	}
	// The volumes that make a claim.
	_made: [for v in _vols if v.newClaim != _|_ {v}]

	// Never suspend, managedBy or a group's scaleStrategy: Kueue and the autoscaler write those, and KubeVela applies a
	// custom resource as a JSON merge patch, which would put the rendered ones back.
	_spec: {
		rayVersion: _c.rayVersion
		authOptions: {
			mode: _c.auth
			if _c.authSecret != _|_ {secretName: _c.authSecret}
		}
		if _c.autoscaling != _|_ {
			enableInTreeAutoscaling: true
			autoscalerOptions: {
				version:            "v2"
				idleTimeoutSeconds: _c.autoscaling.idleTimeoutSeconds
				upscalingMode:      _c.autoscaling.upscalingMode
			}
			if _c.autoscaling.idleTermination != _|_ {
				idleTerminationOptions: {
					timeoutSeconds: _c.autoscaling.idleTermination.timeoutSeconds
					policy:         _c.autoscaling.idleTermination.policy
				}
			}
		}
		headGroupSpec: {
			serviceType: _c.head.serviceType
			rayStartParams: *_c.head.rayStartParams | {}
			template: {
				metadata: labels: _podLabels
				let Res = {cpu: _c.head.cpu, memory: _c.head.memory}
				spec: (_pod & {_main: (_container & {_name: "ray-head", _res: {requests: Res, limits: Res}}).out & {ports: _headPorts}}).out
			}
		}
		if len(_groups) > 0 {
			workerGroupSpecs: [for i, g in _groups {
				groupName:   g.name
				replicas:    g.replicas
				minReplicas: g.minReplicas
				maxReplicas: _max[i]
				if g.numOfHosts != _|_ {numOfHosts: g.numOfHosts}
				rayStartParams: *g.rayStartParams | {}
				template: {
					metadata: labels: _podLabels
					let Limits = {
						cpu:    g.cpu
						memory: g.memory
						if g.gpu != _|_ {(*g.gpuResource | "nvidia.com/gpu"): g.gpu}
						if g.extraResources != _|_ {g.extraResources}
					}
					let Res = {requests: {cpu: g.cpu, memory: g.memory}, limits: Limits}
					spec: (_pod & {_main: (_container & {_name: "ray-worker", _res: Res}).out}).out & {
						if g.nodeSelector != _|_ {nodeSelector: g.nodeSelector}
						if g.tolerations != _|_ {tolerations: g.tolerations}
					}
				}
			}]
		}
	}

	// A Volcano queue goes on the custom resource's labels, where KubeRay reads it.
	_labels: {
		if _c.volcanoQueue != _|_ {
			"ray.io/scheduler-name": "volcano"
			"volcano.sh/queue-name": _c.volcanoQueue
		}
	}

	_clusterErrs: [
		for i, g in _groups if list.Contains([for x in list.Slice(_groups, 0, i) {x.name}], g.name) {"\(_at)workerGroups: \(g.name) is named twice: each group needs a name of its own"},
		for i, g in _groups if g.minReplicas > _max[i] {"\(_at)workerGroups \(g.name): minReplicas \(g.minReplicas) is above maxReplicas \(_max[i])"},
		for i, g in _groups if g.minReplicas <= _max[i] if g.replicas < g.minReplicas || g.replicas > _max[i] {"\(_at)workerGroups \(g.name): replicas \(g.replicas) is outside minReplicas \(g.minReplicas) and maxReplicas \(_max[i])"},
		for g in _groups if g.gpuResource != _|_ if g.gpu == _|_ {"\(_at)workerGroups \(g.name): gpuResource names the device to count, so set gpu too"},
		for e in *_c.env | [] if e.value != _|_ if e.secret != _|_ {"\(_at)env \(e.name) sets both value and secret: give one"},
		for v in _vols if len([for k in ["claim", "newClaim", "configMap", "secret"] if v[k] != _|_ {k}]) != 1 {"\(_at)volumes \(v.name): give one of claim, newClaim, configMap or secret"},
		for i, v in _made for w in list.Slice(_made, 0, i) if w.newClaim.name == v.newClaim.name {"\(_at)volumes \(w.name) and \(v.name) both make claim \(v.newClaim.name): make it in one and name it with claim in the other"},
		if _c.authSecret != _|_ if _c.auth == "disabled" {"\(_at)authSecret holds the token auth token asks for: with auth disabled there is none, so drop it or set auth token"},
	]

	errs: _clusterErrs

	parameter: {
		// +usage=Ray version the cluster runs, matching the image's. Default: 2.61.0
		// +ui:label=Ray Version
		// +ui:placeholder=2.61.0
		rayVersion: *"2.61.0" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
		// +usage=Image for the head and every worker, on rayVersion: keep the two in step. Default: rayproject/ray:2.61.0. Use a -gpu tag for GPU workers, or an image of your own with your code and libraries in it
		// +ui:label=Image
		// +ui:placeholder=rayproject/ray:2.61.0
		image: *"rayproject/ray:2.61.0" | string
		// +usage=The head pod: Ray's scheduler, object directory, dashboard and job server. Keep it out of heavy work with rayStartParams num-cpus 0
		// +ui:label=Head
		head: {
			// +usage=CPU for the head, in cores (1) or millicores (500m). Ray counts the limit as its CPUs. Default: 1
			// +ui:label=CPU
			// +ui:type=CPU
			cpu: *"1" | string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >0
			// +usage=Memory for the head, in bytes or with a suffix such as Gi. Default: 2Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory: *"2Gi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=Type of the head's Service, which carries the dashboard (8265), the client (10001) and Serve (8000). Default: ClusterIP; reach the dashboard with kubectl port-forward
			// +ui:label=Service Type
			serviceType: *"ClusterIP" | "NodePort" | "LoadBalancer"
			// +usage=Arguments to ray start on the head, without the leading dashes, such as num-cpus 0 to keep tasks off it
			// +ui:advanced
			// +ui:label=Ray Start Parameters
			rayStartParams?: [string]: string
		}
		// +usage=Groups of worker pods, each of one size. Leave out for a cluster of the head alone. Kueue admits 17 groups at most
		// +ui:label=Worker Groups
		// +ui:rowKey=name
		// +ui:itemLabel=name
		workerGroups?: [...{
			// +usage=Group name, unique in the cluster
			// +ui:label=Name
			// +ui:placeholder=cpu
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Workers to run. With autoscaling, where the autoscaler starts from. Default: 1
			// +ui:label=Replicas
			replicas: *1 | int & >=0
			// +usage=Fewest workers the autoscaler keeps. Default: 0
			// +ui:label=Min Replicas
			minReplicas: *0 | int & >=0
			// +usage=Most workers the autoscaler starts. Default: replicas
			// +ui:label=Max Replicas
			maxReplicas?: int & >=0
			// +usage=CPU per worker, in cores (2) or millicores (500m). Ray counts the limit as the worker's CPUs. Default: 1
			// +ui:label=CPU
			// +ui:type=CPU
			cpu: *"1" | string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >0
			// +usage=Memory per worker, in bytes or with a suffix such as Gi. Default: 2Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory: *"2Gi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=GPUs per worker, which Ray counts as its GPUs
			// +ui:label=GPUs
			gpu?: int & >=1
			// +usage=The device resource GPUs are counted as. Default: nvidia.com/gpu
			// +ui:advanced
			// +ui:label=GPU Resource
			// +ui:placeholder=nvidia.com/gpu
			gpuResource?: string
			// +usage=More device resources per worker, such as nvidia.com/gpumem for a HAMi slice of a GPU
			// +ui:advanced
			// +ui:label=Extra Resources
			extraResources?: [string]: string | int
			// +usage=Pods per replica, for a multi-host slice such as a TPU pod: each replica's pods start and stop together
			// +ui:advanced
			// +ui:label=Hosts per Replica
			numOfHosts?: int & >=1
			// +usage=Arguments to ray start on these workers, without the leading dashes, such as resources for custom resources
			// +ui:advanced
			// +ui:label=Ray Start Parameters
			rayStartParams?: [string]: string
			// +usage=Run these workers only on nodes with these labels, such as GPU nodes
			// +ui:advanced
			// +ui:label=Node Selector
			nodeSelector?: [string]: string
			// +usage=Taints these workers tolerate, such as the one GPU nodes carry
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
			}]
		}]
		// +usage=Environment variables on every Ray container, each a value or a key of a Secret in the namespace
		// +ui:label=Environment
		// +ui:rowKey=name
		// +ui:itemLabel=name
		env?: [...{
			// +usage=Variable name
			name: =~"^[-._a-zA-Z][-._a-zA-Z0-9]*$"
			// +usage=Its value
			value?: string
			// +usage=A key of a Secret to take the value from instead
			// +ui:label=From Secret
			secret?: {
				// +usage=Secret in the namespace
				// +ui:type=SecretSelect
				name: string
				// +usage=Key in the Secret
				// +ui:type=SecretKeySelect
				key: string
			}
		}]
		// +usage=Volumes mounted on every Ray container, each a PersistentVolumeClaim, ConfigMap or Secret in the namespace, or a claim the component makes
		// +ui:advanced
		// +ui:label=Volumes
		// +ui:rowKey=name
		// +ui:itemLabel=name
		volumes?: [...{
			// +usage=Volume name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Where it is mounted
			// +ui:label=Mount Path
			// +ui:placeholder=/data
			mountPath: =~"^/"
			// +usage=Mount it read-only
			// +ui:label=Read Only
			readOnly: *false | bool
			// +usage=A PersistentVolumeClaim to mount that is already there, or that another component makes
			// +ui:label=Claim
			claim?: string
			// +usage=A PersistentVolumeClaim the component makes and mounts, deleted with the component. Another component mounts it by naming it in claim
			// +ui:label=New Claim
			newClaim?: {
				// +usage=Claim name, unique in the namespace
				// +ui:label=Name
				// +ui:placeholder=models
				name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=Storage it asks for, such as 10Gi. Once made it can only grow, and only on a StorageClass that allows expansion
				// +ui:label=Size
				// +ui:type=Memory
				size: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				// +usage=ReadWriteOnce mounts it on one node, ReadWriteMany on many, which a cluster spread over nodes needs, ReadOnlyMany read-only on many, ReadWriteOncePod on one pod. Fixed once made. Default: ReadWriteOnce
				// +ui:label=Access Mode
				accessMode: *"ReadWriteOnce" | "ReadWriteMany" | "ReadOnlyMany" | "ReadWriteOncePod"
				// +usage=StorageClass to provision it from. Fixed once made. Default: the cluster's default StorageClass
				// +ui:advanced
				// +ui:label=Storage Class
				storageClass?: string
			}
			// +usage=A ConfigMap to mount
			// +ui:label=ConfigMap
			configMap?: string
			// +usage=A Secret to mount
			// +ui:label=Secret
			// +ui:type=SecretSelect
			secret?: string
		}]
		// +usage=Ray's autoscaler: it starts workers for tasks that wait, between each group's minReplicas and maxReplicas, and stops idle ones. KubeVela puts each group's replicas back on its next apply, so pair it with an apply-once policy, as the docs show
		// +ui:label=Autoscaling
		autoscaling?: {
			// +usage=Seconds a worker sits idle before it is stopped. Default: 60
			// +ui:label=Idle Timeout Seconds
			idleTimeoutSeconds: *60 | int & >=0
			// +usage=How fast it scales up: Conservative adds no more than the pending tasks need, Aggressive as many as it may at once. Default: Default
			// +ui:label=Upscaling Mode
			upscalingMode: *"Default" | "Conservative" | "Aggressive"
			// +usage=Suspend or delete the whole cluster once it has been idle this long. Needs KubeRay 1.8 and Ray 2.60 or later
			// +ui:advanced
			// +ui:label=Idle Termination
			idleTermination?: {
				// +usage=Seconds the cluster sits idle first
				// +ui:label=Timeout Seconds
				timeoutSeconds: int & >=1
				// +usage=Suspend keeps the RayCluster to start again; Delete removes it, and KubeVela makes it again on its next apply. Default: Suspend
				// +ui:label=Policy
				policy: *"Suspend" | "Delete"
			}
		}
		// +usage=Ray's own auth: token requires a token, which KubeRay makes in a Secret per cluster, for the dashboard API, job submission and the client; disabled leaves them open to anyone who reaches the head. Default: token
		// +ui:label=Auth
		// +ui:optionLabel=token:Token
		// +ui:optionLabel=disabled:Disabled
		auth: *"token" | "disabled"
		// +usage=A Secret in the namespace holding the token, under the key auth_token, for KubeRay to use instead of making one named for each cluster. Name one to reach every cluster with one token, such as a pod monitor scraping Ray's metrics, which token auth covers too
		// +ui:advanced
		// +ui:label=Auth Secret
		// +ui:type=SecretSelect
		authSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Volcano queue to gang-schedule the cluster in: the head and every worker start together or not at all. Needs the addon's batchScheduler volcano
		// +ui:advanced
		// +ui:label=Volcano Queue
		// +ui:requiresAddon=volcano
		volcanoQueue?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Secrets in the namespace holding the credentials to pull the image
		// +ui:advanced
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
		// +usage=ServiceAccount the Ray pods run as, such as one with cloud storage access. Default: the namespace's default
		// +ui:advanced
		// +ui:label=Service Account
		serviceAccountName?: string
	}
}
