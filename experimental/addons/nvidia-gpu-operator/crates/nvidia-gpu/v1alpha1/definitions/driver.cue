driver: {
	type:        "component"
	alias:       "NVIDIA Driver"
	description: "An NVIDIADriver: the NVIDIA driver one node pool runs, picked by node labels, so pools can run different versions or kernel modules. Needs the nvidia-gpu-operator addon with driver=pools."
	attributes: {
		workload: {
			definition: {
				apiVersion: "nvidia.com/v1alpha1"
				kind:       "NVIDIADriver"
			}
			type: "nvidiadrivers.nvidia.com"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.state | "") == "ready"
				"""#
			customStatus: #"""
				import "strings"

				_s: *context.output.status | {}
				_v: context.output.spec.version
				_sel: *context.output.spec.nodeSelector | {}
				_where: [if len(_sel) > 0 {"the nodes with \(strings.Join([for k, v in _sel {"\(k)=\(v)"}], ", "))"}, "every GPU node no other driver selects"][0]
				_why: [for c in *_s.conditions | [] if (c.type == "Error" && c.status == "True") || (c.type == "Ready" && c.status == "False") if c.message != _|_ if c.message != "" {c.message}]
				_state: *_s.state | ""
				message: [
					if _state == "ready" {"Driver \(_v) ready on \(_where)"},
					if _state == "notReady" && len(_why) > 0 {"Installing driver \(_v) on \(_where): \(_why[0])"},
					if _state == "notReady" {"Installing driver \(_v) on \(_where)"},
					if _state == "ignored" || _state == "disabled" {"The operator ignores NVIDIADriver resources while it runs the driver itself: enable the nvidia-gpu-operator addon with driver=pools"},
					"Waiting for the GPU Operator to pick up driver \(_v)",
				][0]
				"""#
			details: #"""
				import "strings"

				state:        *context.output.status.state | ""
				version:      context.output.spec.version
				nodeSelector: strings.Join([for k, v in *context.output.spec.nodeSelector | {} {"\(k)=\(v)"}], ",")
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "nvidia.com/v1alpha1"
		kind:       "NVIDIADriver"
		metadata: name: context.name
		spec: {
			repository:       parameter.repository
			image:            parameter.image
			version:          parameter.version
			kernelModuleType: parameter.kernelModuleType
			usePrecompiled:   parameter.usePrecompiled
			driverType:       parameter.driverType
			if parameter.default {default: true}
			if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
			tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}]
			if parameter.upgradePolicy != _|_ {upgradePolicy: parameter.upgradePolicy}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: parameter.imagePullSecrets}
		}
	}

	errs: [
		if !parameter.default if parameter.nodeSelector == _|_ {"nodeSelector picks the nodes this driver runs on: give one, or set default for every GPU node no other driver selects"},
		if parameter.default if parameter.nodeSelector != _|_ {"a default driver runs on every GPU node no other driver selects: it takes no nodeSelector"},
		if context.name == "default" {"the addon's own NVIDIADriver is named default: name this component something else"},
	]

	parameter: {
		// +usage=Driver version, such as 580.95.05; with usePrecompiled, the branch alone, such as 580
		// +ui:label=Version
		// +ui:placeholder=580.95.05
		version: =~"^[0-9]+(\\.[0-9]+){0,2}$"
		// +usage=Labels of the nodes this driver runs on, such as nvidia.com/gpu.product. Each GPU node takes one driver: pools must not overlap
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=The driver for every GPU node no other NVIDIADriver selects, in place of the addon's own default one. Takes no nodeSelector
		// +ui:label=Default
		default: *false | bool
		// +usage=Kernel modules: auto, picked by the driver version and GPU; open, NVIDIA's open modules, which Hopper and Blackwell GPUs need from driver 560; proprietary. Default: auto
		// +ui:label=Kernel Module Type
		// +ui:optionLabel=auto:Auto
		// +ui:optionLabel=open:Open
		// +ui:optionLabel=proprietary:Proprietary
		kernelModuleType: *"auto" | "open" | "proprietary"
		// +usage=Use NVIDIA's precompiled driver images, built for the node's kernel, rather than compiling on each node. version then names the branch alone
		// +ui:label=Precompiled
		usePrecompiled: *false | bool
		// +usage=gpu for GPU passthrough and bare metal; vgpu for a vGPU guest driver; vgpu-host-manager for the vGPU host. Default: gpu
		// +ui:advanced
		// +ui:label=Driver Type
		// +ui:optionLabel=gpu:GPU
		// +ui:optionLabel=vgpu:vGPU guest
		// +ui:optionLabel=vgpu-host-manager:vGPU host manager
		driverType: *"gpu" | "vgpu" | "vgpu-host-manager"
		// +usage=How the operator rolls a new driver version across the pool's nodes
		// +ui:advanced
		// +ui:label=Upgrade Policy
		upgradePolicy?: {
			// +usage=Upgrade the driver on each node when this changes. Default: true
			// +ui:label=Auto Upgrade
			autoUpgrade: *true | bool
			// +usage=Nodes upgraded at once; 0 for all of them. Default: 1
			// +ui:label=Max Parallel Upgrades
			maxParallelUpgrades: *1 | int & >=0
			// +usage=The most nodes that may be unavailable during the upgrade, as a number or a percentage. Default: 25%
			// +ui:label=Max Unavailable
			// +ui:placeholder=25%
			maxUnavailable: *"25%" | =~"^[0-9]+%?$"
		}
		// +usage=Registry and path the driver image comes from. Default: nvcr.io/nvidia
		// +ui:advanced
		// +ui:label=Repository
		// +ui:placeholder=nvcr.io/nvidia
		repository: *"nvcr.io/nvidia" | string
		// +usage=Driver image name. Default: driver
		// +ui:advanced
		// +ui:label=Image
		// +ui:placeholder=driver
		image: *"driver" | string
		// +usage=Secrets in the gpu-operator namespace holding the credentials to pull the driver image
		// +ui:advanced
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
	}
}
