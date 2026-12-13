import "encoding/json"

"gpu-claim": {
	type:        "trait"
	alias:       "GPU Claim"
	description: "Experimental. Claims NVIDIA GPUs for a container through Dynamic Resource Allocation, from the gpu.nvidia.com device class the addon's allocation dra serves: a ResourceClaimTemplate giving each pod its own GPUs, or one ResourceClaim every pod shares, with CEL selectors on the GPU model and memory."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		podDisruptive: true
		status: {
			// A template has no status: it is ready once it exists. A shared claim is allocated with the first pod the
			// scheduler places.
			healthPolicy: #"""
				isHealth: context.outputs.claim.kind == "ResourceClaimTemplate" || context.outputs.claim.status.allocation != _|_
				"""#
			customStatus: #"""
				import "strings"

				_c: context.outputs.claim
				_count: *parameter.count | 1
				_gpus: [if _count == 1 {"1 GPU"}, "\(_count) GPUs"][0]
				_models: [if parameter.products != _|_ {", \(strings.Join(parameter.products, " or "))"}, ""][0]
				_results: *_c.status.allocation.devices.results | []
				message: [
					if _c.kind == "ResourceClaimTemplate" {"Each pod claims \(_gpus) of class gpu.nvidia.com\(_models). The scheduler allocates them as it places each pod"},
					if len(_results) > 0 {"Every pod shares \(_gpus) of class gpu.nvidia.com\(_models), allocated on \(_results[0].pool): \(strings.Join([for r in _results {r.device}], ", "))"},
					"Every pod shares \(_gpus) of class gpu.nvidia.com\(_models), not allocated yet: the scheduler allocates it with the first pod it places",
				][0]
				"""#
			details: #"""
				deviceClass: "gpu.nvidia.com"
				count:       "\(*parameter.count | 1)"
				claim:       context.outputs.claim.metadata.name
				"""#
		}
	}
}

template: {
	// A +patchKey patch matches by a concrete name, so the default is resolved here rather than left to the parameter.
	_container: [if parameter.container != _|_ {parameter.container}, context.name][0]
	_name: "\(context.name)-gpu"
	_selectors: [
		if parameter.products != _|_ {{cel: expression: "device.attributes[\"gpu.nvidia.com\"].productName in \(json.Marshal(parameter.products))"}},
		if parameter.minMemory != _|_ {{cel: expression: "device.capacity[\"gpu.nvidia.com\"].memory.compareTo(quantity(\"\(parameter.minMemory)Mi\")) >= 0"}},
	]
	_devices: requests: [{
		name: "gpu"
		exactly: {
			deviceClassName: "gpu.nvidia.com"
			count:           parameter.count
			if len(_selectors) > 0 {selectors: _selectors}
		}
	}]

	outputs: claim: {
		apiVersion: "resource.k8s.io/v1"
		metadata: name: _name
		if !parameter.share {
			kind: "ResourceClaimTemplate"
			spec: spec: devices: _devices
		}
		if parameter.share {
			kind: "ResourceClaim"
			spec: devices: _devices
		}
	}

	_pod: {
		// +patchKey=name
		resourceClaims: [{
			name: "gpu"
			if !parameter.share {resourceClaimTemplateName: _name}
			if parameter.share {resourceClaimName: _name}
		}]
		// +patchKey=name
		containers: [{
			name: _container
			resources: claims: [{name: "gpu"}]
		}]
	}
	patch: spec: {
		if context.output.spec.template != _|_ {template: spec: _pod}
		if context.output.spec.jobTemplate != _|_ {jobTemplate: spec: template: spec: _pod}
	}

	parameter: {
		// +usage=GPUs the claim asks for. Default: 1
		// +ui:label=GPUs
		count: *1 | int & >=1
		// +usage=The container that uses the GPUs. Default: the one named as the component
		// +ui:label=Container
		// +ui:placeholder=inference
		container?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=GPU models to take, by the DRA driver's productName, which keeps the spaces, such as NVIDIA H100 80GB HBM3. Leave empty for any
		// +ui:label=GPU Models
		// +ui:placeholder=NVIDIA H100 80GB HBM3
		products?: [...=~"^[^\"\\\\]+$"]
		// +usage=The least memory each GPU must have, in MiB, such as 40960 for 40 GiB
		// +ui:label=Minimum GPU Memory (MiB)
		minMemory?: int & >=1
		// +usage=One claim every pod shares, the same GPUs for all of them, rather than a claim per pod. For pods that must see one device, such as a model server and its workers
		// +ui:label=Share One Claim
		share: *false | bool
	}
}
