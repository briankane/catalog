gpu: {
	type:        "trait"
	alias:       "GPU"
	description: "Gives a container NVIDIA GPUs through the device plugin: a limit on nvidia.com/gpu (or a MIG profile or shared GPU), a toleration for GPU nodes' taint, and node affinity on the GPU model and memory that GPU feature discovery labels nodes with."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		podDisruptive: true
		// A trait's status sees only its own outputs, not the workload it patches, so it reports what it asked for.
		status: {
			// parameter here is as written, without its defaults.
			customStatus: #"""
				import "strings"

				_count: *parameter.count | 1
				_on: [
					if parameter.products != _|_ {"on \(strings.Join(parameter.products, " or "))"},
					"on any GPU node",
				][0]
				_memory: [if parameter.minMemory != _|_ {", with at least \(parameter.minMemory) MiB of GPU memory"}, ""][0]
				message: "\(_count) \(*parameter.resource | "nvidia.com/gpu") per pod, \(_on)\(_memory). A pod no GPU node can take waits as Pending, saying so in its events"
				"""#
			details: #"""
				count:    "\(*parameter.count | 1)"
				resource: *parameter.resource | "nvidia.com/gpu"
				"""#
		}
	}
}

template: {
	// A +patchKey patch matches by a concrete name, so the default is resolved here rather than left to the parameter.
	_container: [if parameter.container != _|_ {parameter.container}, context.name][0]
	_match: [
		if parameter.products != _|_ {{key: "nvidia.com/gpu.product", operator: "In", values: parameter.products}},
		// GPU feature discovery labels nodes with each GPU's memory in MiB; Gt is strictly greater.
		if parameter.minMemory != _|_ {{key: "nvidia.com/gpu.memory", operator: "Gt", values: ["\(parameter.minMemory-1)"]}},
	]
	_pod: {
		// +patchKey=name
		containers: [{
			name: _container
			resources: limits: (parameter.resource): parameter.count
		}]
		if parameter.tolerate {
			// +patchKey=key
			tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}]
		}
		if len(_match) > 0 {
			affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: _match}]
		}
		if parameter.runtimeClassName != _|_ {runtimeClassName: parameter.runtimeClassName}
	}

	patch: spec: {
		if context.output.spec.template != _|_ {template: spec: _pod}
		if context.output.spec.jobTemplate != _|_ {jobTemplate: spec: template: spec: _pod}
	}

	parameter: {
		// +usage=GPUs each pod's container gets. Default: 1
		// +ui:label=GPUs
		count: *1 | int & >=1
		// +usage=The resource to ask for: nvidia.com/gpu for a whole GPU, or a time-sliced or MPS share where the addon's sharing is on; a MIG profile such as nvidia.com/mig-1g.10gb under the mixed MIG strategy. Default: nvidia.com/gpu
		// +ui:label=Resource
		// +ui:placeholder=nvidia.com/gpu
		resource: *"nvidia.com/gpu" | =~"^nvidia\\.com/[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=The container that gets the GPUs. Default: the one named as the component
		// +ui:label=Container
		// +ui:placeholder=inference
		container?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=GPU models the pods may run on, as GPU feature discovery labels nodes with them (nvidia.com/gpu.product), spaces as hyphens. Leave empty for any
		// +ui:label=GPU Models
		// +ui:placeholder=NVIDIA-A100-SXM4-80GB
		products?: [...string]
		// +usage=The least memory each GPU must have, in MiB, from the node's nvidia.com/gpu.memory label, such as 40960 for 40 GiB
		// +ui:label=Minimum GPU Memory (MiB)
		minMemory?: int & >=1
		// +usage=Tolerate the nvidia.com/gpu NoSchedule taint GPU node pools usually carry. Default: true
		// +ui:label=Tolerate GPU Nodes
		tolerate: *true | bool
		// +usage=RuntimeClass to run the pods with, such as nvidia where the nodes' containerd doesn't run NVIDIA's runtime by default. Leave empty for the node's default
		// +ui:advanced
		// +ui:label=Runtime Class
		// +ui:placeholder=nvidia
		runtimeClassName?: string
	}
}
