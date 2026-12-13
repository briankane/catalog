import "vela/test"

_base: {
	definition: "nvidia-gpu/v1alpha1/driver"
	context: {name: "h100-open", namespace: "gpu-platform"}
}

"a driver for one node pool, with the operator's defaults": test.#ComponentRender & _base & {
	parameter: {version: "580.95.05", nodeSelector: "nvidia.com/gpu.product": "NVIDIA-H100-80GB-HBM3"}
	expect: output: {
		apiVersion: "nvidia.com/v1alpha1"
		kind:       "NVIDIADriver"
		metadata: name: "h100-open"
		spec: {
			repository:       "nvcr.io/nvidia"
			image:            "driver"
			version:          "580.95.05"
			kernelModuleType: "auto"
			usePrecompiled:   false
			driverType:       "gpu"
			nodeSelector: {"nvidia.com/gpu.product": "NVIDIA-H100-80GB-HBM3"} @exact()
			tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}] @exact()
		} @exact()
	}
}

"open kernel modules, precompiled, with an upgrade policy and pull secrets": test.#ComponentRender & _base & {
	parameter: {
		version:          "580"
		kernelModuleType: "open"
		usePrecompiled:   true
		nodeSelector: pool: "h100"
		upgradePolicy: {maxParallelUpgrades: 2, maxUnavailable: "50%"}
		imagePullSecrets: ["ngc-creds"]
		repository: "registry.example.com/nvidia"
	}
	expect: output: spec: {
		kernelModuleType: "open"
		usePrecompiled:   true
		version:          "580"
		repository:       "registry.example.com/nvidia"
		upgradePolicy: {autoUpgrade: true, maxParallelUpgrades: 2, maxUnavailable: "50%"} @exact()
		imagePullSecrets: ["ngc-creds"]
	}
}

"default is the driver for every GPU node no other driver selects": test.#ComponentRender & _base & {
	parameter: {version: "580.95.05", default: true}
	expect: output: spec: {default: true, nodeSelector?: _|_}
}

"refuses a pool driver with no nodeSelector": test.#ComponentRender & _base & {
	parameter: version: "580.95.05"
	expect: error: =~"nodeSelector picks the nodes this driver runs on: give one, or set default for every GPU node no other driver selects"
}

"refuses a default driver with a nodeSelector": test.#ComponentRender & _base & {
	parameter: {version: "580.95.05", default: true, nodeSelector: pool: "h100"}
	expect: error: =~"a default driver runs on every GPU node no other driver selects: it takes no nodeSelector"
}

"refuses the name the chart's own driver has": test.#ComponentRender & {
	definition: "nvidia-gpu/v1alpha1/driver"
	context: {name: "default", namespace: "gpu-platform"}
	parameter: {version: "580.95.05", nodeSelector: pool: "h100"}
	expect: error: =~"the addon's own NVIDIADriver is named default: name this component something else"
}

"refuses a version that isn't one": test.#ComponentRender & _base & {
	parameter: {version: "latest", nodeSelector: pool: "h100"}
	expect: error: =~"latest"
}

_status: test.#ComponentStatus & _base & {
	parameter: {version: "580.95.05", nodeSelector: pool: "h100"}
}

"healthy once the operator reports it ready": _status & {
	observed: output: status: {state: "ready", namespace: "gpu-operator", conditions: [{type: "Ready", status: "True", reason: "Reconciled", message: "", lastTransitionTime: "2026-12-13T10:00:00Z"}]}
	expect: {
		healthy: true
		message: "Driver 580.95.05 ready on the nodes with pool=h100"
		details: {state: "ready", version: "580.95.05", nodeSelector: "pool=h100"}
	}
}

"installing says why it isn't ready yet": _status & {
	observed: output: status: {state: "notReady", namespace: "gpu-operator", conditions: [
		{type: "Ready", status: "False", reason: "DriverNotReady", message: "", lastTransitionTime: "2026-12-13T10:00:00Z"},
		{type: "Error", status: "True", reason: "DriverNotReady", message: "Waiting for driver pod to be ready", lastTransitionTime: "2026-12-13T10:00:00Z"},
	]}
	expect: {
		healthy: false
		message: "Installing driver 580.95.05 on the nodes with pool=h100: Waiting for driver pod to be ready"
	}
}

"disabled when the addon runs the driver itself": _status & {
	observed: output: status: {state: "disabled", conditions: [{type: "Error", status: "True", reason: "Reconciled", message: "useNvidiaDriverCRD is not enabled in ClusterPolicy", lastTransitionTime: "2026-12-13T10:00:00Z"}]}
	expect: {
		healthy: false
		message: "The operator ignores NVIDIADriver resources while it runs the driver itself: enable the nvidia-gpu-operator addon with driver=pools"
	}
}

"waiting before the operator has seen it": _status & {
	expect: {
		healthy: false
		message: "Waiting for the GPU Operator to pick up driver 580.95.05"
	}
}
