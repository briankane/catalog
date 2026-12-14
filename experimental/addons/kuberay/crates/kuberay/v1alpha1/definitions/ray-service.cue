import (
	"encoding/yaml"
	"list"
)

"ray-service": {
	type:        "component"
	description: "A Ray Serve service: applications served from a Ray cluster made for them, which KubeRay upgrades with no downtime by starting a new cluster and moving traffic to it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ray.io/v1"
				kind:       "RayService"
			}
			type: "rayservices.ray.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: len([for c in *context.output.status.conditions | [] if c.type == "Ready" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				import "strings"

				_s: *context.output.status | {}
				_conds: {for c in *_s.conditions | [] {(c.type): c}}
				_true: {for c in *_s.conditions | [] if c.status == "True" {(c.type): true}}
				_apps: *_s.activeServiceStatus.applicationStatuses | {}
				_n: len([for k, _ in _apps {k}])
				_ep: *_s.numServeEndpoints | 0
				_pending: *_s.pendingServiceStatus.rayClusterName | ""
				_upgrading: [
					if _true.UpgradeInProgress != _|_ if _pending != "" {", upgrading to \(_pending)"},
					if _true.UpgradeInProgress != _|_ {", upgrading"},
					"",
				][0]
				_ready: *_conds.Ready | {}
				_why: [if _ready.message != _|_ {_ready.message}, if _ready.reason != _|_ {_ready.reason}, "starting"][0]
				_bad: [for k, a in _apps if a.status != "RUNNING" {"\(k) \(a.status)\([if a.message != _|_ {": \(a.message)"}, ""][0])"}]
				message: [
					if context.output.status == _|_ {"Waiting for KubeRay"},
					if _true.Ready != _|_ {"Serving \(_n) application\([if _n == 1 {""}, "s"][0]) on \(_ep) endpoint\([if _ep == 1 {""}, "s"][0])\(_upgrading)"},
					"Not ready: \(strings.Join([_why, for b in _bad {b}], "; "))",
				][0]
				"""#
			details: #"""
				import "strings"

				$s: *context.output.status | {}
				$ready: len([for c in *$s.conditions | [] if c.type == "Ready" && c.status == "True" {c}]) > 0
				$apps: *$s.activeServiceStatus.applicationStatuses | {}
				state: [if context.output.status == _|_ {"Waiting"}, if $ready {"Ready"}, "Not ready"][0]
				if len([for k, _ in $apps {k}]) > 0 {applications: strings.Join([for k, a in $apps {"\(k) \(a.status)"}], ", ")}
				if $s.numServeEndpoints != _|_ {endpoints: "\($s.numServeEndpoints)"}
				if $s.activeServiceStatus.rayClusterName != _|_ {cluster: $s.activeServiceStatus.rayClusterName}
				if $ready {serveService: "\(context.output.metadata.name)-serve-svc:8000"}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "ray.io/v1"
		kind:       "RayService"
		metadata: {
			name: context.name
			if _c.volcanoQueue != _|_ {labels: _labels}
		}
		spec: {
			serveConfigV2: yaml.Marshal({applications: _apps})
			upgradeStrategy: {
				type: _upgradeTypes[parameter.upgrade]
				if parameter.upgrade == "Incremental" if parameter.incremental != _|_ {
					let I = parameter.incremental
					clusterUpgradeOptions: {
						gatewayRef: {
							name: I.gatewayRef.name
							if I.gatewayRef.namespace != _|_ {namespace: I.gatewayRef.namespace}
						}
						stepSizePercent: I.stepSizePercent
						intervalSeconds: I.intervalSeconds
						maxSurgePercent: I.maxSurgePercent
					}
				}
			}
			rayClusterConfig: _spec
		}
	}

	_upgradeTypes: {NewCluster: "NewCluster", None: "None", Incremental: "NewClusterWithIncrementalUpgrade"}

	// Serve's config for each application, as its YAML names the fields.
	_apps: [for a in parameter.applications {
		if a.args != _|_ {args: a.args}
		if a.deployments != _|_ {deployments: a.deployments}
		import_path:  a.importPath
		name:         a.name
		route_prefix: a.routePrefix
		if a.runtimeEnv != _|_ {
			runtime_env: {
				if a.runtimeEnv.envVars != _|_ {env_vars: a.runtimeEnv.envVars}
				if a.runtimeEnv.pip != _|_ {pip: a.runtimeEnv.pip}
				if a.runtimeEnv.workingDir != _|_ {working_dir: a.runtimeEnv.workingDir}
			}
		}
	}]

	// The cluster's settings, and where they sit in the parameters, for the refusals to name.
	_c:  parameter.cluster
	_at: "cluster."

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

	let Apps = parameter.applications
	errs: [
		if len(Apps) == 0 {"applications: give at least one Serve application"},
		for i, a in Apps if list.Contains([for x in list.Slice(Apps, 0, i) {x.name}], a.name) {"applications: \(a.name) is named twice: each application needs a name of its own"},
		for i, a in Apps for x in list.Slice(Apps, 0, i) if x.routePrefix == a.routePrefix if x.name != a.name {"applications: \(a.name) takes route \(a.routePrefix) from \(x.name): give each its own routePrefix"},
		if parameter.upgrade == "Incremental" if parameter.incremental == _|_ {"upgrade Incremental moves traffic through a Gateway: set incremental.gatewayRef, stepSizePercent and intervalSeconds"},
		if parameter.upgrade != "Incremental" if parameter.incremental != _|_ {"incremental only applies to upgrade Incremental"},
		if parameter.incremental != _|_ if parameter.incremental.stepSizePercent > parameter.incremental.maxSurgePercent {"incremental.stepSizePercent \(parameter.incremental.stepSizePercent) is above maxSurgePercent \(parameter.incremental.maxSurgePercent)"},
		for e in _clusterErrs {e},
	]

	parameter: {
		// +usage=The Ray Serve applications to run, each from an import path in the image or in its runtimeEnv's workingDir
		// +ui:label=Applications
		// +ui:rowKey=name
		// +ui:itemLabel=name
		applications: [...{
			// +usage=Application name, unique in the service
			// +ui:label=Name
			// +ui:placeholder=fruit_app
			name: =~"^[A-Za-z0-9_-]+$"
			// +usage=Where Serve finds the application: a module, then a colon or dot, then the bound deployment in it
			// +ui:label=Import Path
			// +ui:placeholder=fruit.deployment_graph
			importPath: string & !=""
			// +usage=HTTP path the application answers on, unique in the service. Default: /
			// +ui:label=Route Prefix
			// +ui:placeholder=/fruit
			routePrefix: *"/" | =~"^/"
			// +usage=Ray's runtime environment for the application: code from workingDir, pip packages and environment variables
			// +ui:label=Runtime Environment
			runtimeEnv?: {
				// +usage=The application's code: a zip archive by URL (https, s3, gs), unpacked as the working directory on every node
				// +ui:label=Working Directory
				// +ui:placeholder=https://github.com/example/serve/archive/main.zip
				workingDir?: string
				// +usage=pip packages installed for the application, as pip takes them
				// +ui:label=Pip Packages
				pip?: [...string]
				// +usage=Environment variables for the application's replicas
				// +ui:label=Environment Variables
				envVars?: [string]: string
			}
			// +usage=Arguments passed to the application's builder, as Serve's args take them
			// +ui:advanced
			// +ui:label=Arguments
			// +ui:type=YAML
			args?: {...}
			// +usage=Per-deployment settings over the code's, as Serve's deployments list takes them: name, num_replicas, autoscaling_config, ray_actor_options and the rest
			// +ui:advanced
			// +ui:label=Deployments
			// +ui:type=YAML
			deployments?: [...{...}]
		}]
		// +usage=How a change to the cluster rolls out: NewCluster starts a new cluster and moves traffic once it serves, None changes the cluster in place, Incremental moves traffic step by step through a Gateway. Default: NewCluster
		// +ui:label=Upgrade
		// +ui:optionLabel=NewCluster:New Cluster
		// +ui:optionLabel=None:In Place
		// +ui:optionLabel=Incremental:Incremental
		upgrade: *"NewCluster" | "None" | "Incremental"
		// +usage=How Incremental moves traffic. Needs KubeRay 1.8, a Gateway API implementation and the RayServiceIncrementalUpgrade feature gate, on by default
		// +ui:label=Incremental Upgrade
		// +ui:showWhen=upgrade == "Incremental"
		// +ui:requiresAddon=gateway-api
		incremental?: {
			// +usage=The Gateway the serve traffic goes through, which KubeRay routes with an HTTPRoute
			// +ui:label=Gateway
			gatewayRef: {
				// +usage=Gateway name
				name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=Gateway namespace. Default: the service's
				namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			}
			// +usage=Percent of traffic moved to the new cluster at each step
			// +ui:label=Step Size Percent
			stepSizePercent: int & >=1 & <=100
			// +usage=Seconds between steps
			// +ui:label=Interval Seconds
			intervalSeconds: int & >=1
			// +usage=Most capacity, as a percent of the old cluster's, the new one scales up ahead of the traffic. Default: 100
			// +ui:label=Max Surge Percent
			maxSurgePercent: *100 | int & >=1 & <=100
		}
		// +usage=The cluster the applications run on. The same settings as the kuberay/v1alpha1/ray-cluster component
		// +ui:label=Cluster
		cluster: {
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
}
