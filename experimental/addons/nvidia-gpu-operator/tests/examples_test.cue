// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_guidePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: inference
	  namespace: default
	spec:
	  components:
	    - name: inference
	      type: webservice
	      properties:
	        image: ghcr.io/example/inference:2.1.0
	        ports:
	          - port: 8000
	            expose: true
	      traits:
	        - type: nvidia-gpu/v1alpha1/gpu
	          properties:
	            count: 1
	            minMemory: 24576
	"""#)

_gpuPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: vector-search
	  namespace: default
	spec:
	  components:
	    - name: vector-search
	      type: webservice
	      properties:
	        image: ghcr.io/example/vector-search:1.4.0
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: nvidia-gpu/v1alpha1/gpu
	          properties:
	            products:
	              - NVIDIA-A100-SXM4-80GB
	              - NVIDIA-H100-80GB-HBM3
	            minMemory: 40960
	    - name: reindex
	      type: cron-task
	      properties:
	        image: ghcr.io/example/vector-reindex:1.4.0
	        schedule: "0 2 * * *"
	      traits:
	        - type: nvidia-gpu/v1alpha1/gpu
	          properties:
	            resource: nvidia.com/mig-1g.10gb
	"""#)

_gpu_claimPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: llm-batch
	  namespace: default
	spec:
	  components:
	    - name: llm-batch
	      type: task
	      properties:
	        image: ghcr.io/example/llm-batch:0.9.0
	        count: 4
	      traits:
	        - type: nvidia-gpu/v1alpha1/gpu-claim
	          properties:
	            products:
	              - NVIDIA H100 80GB HBM3
	"""#)

_driverPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: gpu-drivers
	  namespace: default
	spec:
	  components:
	    - name: h100-open
	      type: nvidia-gpu/v1alpha1/driver
	      properties:
	        version: 580.95.05
	        kernelModuleType: open
	        nodeSelector:
	          nvidia.com/gpu.product: NVIDIA-H100-80GB-HBM3
	    - name: a10-570
	      type: nvidia-gpu/v1alpha1/driver
	      properties:
	        version: 570.195.03
	        nodeSelector:
	          nvidia.com/gpu.product: NVIDIA-A10
	"""#)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: _c.type
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: _c.properties
}

// The workload each component type renders, as far as the traits read it.
_workloads: {
	webservice: {apiVersion: "apps/v1", kind: "Deployment", spec: template: spec: containers: [{name: _n, image: "x"}]}
	task: {apiVersion: "batch/v1", kind: "Job", spec: template: spec: {restartPolicy: "Never", containers: [{name: _n, image: "x"}]}}
	"cron-task": {apiVersion: "batch/v1", kind: "CronJob", spec: {schedule: "0 2 * * *", jobTemplate: spec: template: spec: containers: [{name: _n, image: "x"}]}}
	_n: string
}
_trait: {
	_page:      _
	_ci:        *0 | int
	_i:         *0 | int
	_c:         _page.spec.components[_ci]
	_t:         _c.traits[_i]
	definition: _t.type
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	workload: (_workloads & {_n: _c.name})[_c.type] & {metadata: name: _c.name}
	parameter: _t.properties
}

"the guide's inference server gets one GPU with 24 GiB or more": test.#TraitRender & _trait & {
	_page: _guidePage
	expect: output: spec: template: spec: {
		containers: [{name: "inference", resources: limits: "nvidia.com/gpu": 1}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "nvidia.com/gpu.memory", operator: "Gt", values: ["24575"]}]}]
	}
}

"the gpu page's search service runs on an A100 or H100": test.#TraitRender & _trait & {
	_page: _gpuPage
	expect: output: spec: template: spec: {
		containers: [{name: "vector-search", resources: limits: "nvidia.com/gpu": 1}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [
			{key: "nvidia.com/gpu.product", operator: "In", values: ["NVIDIA-A100-SXM4-80GB", "NVIDIA-H100-80GB-HBM3"]},
			{key: "nvidia.com/gpu.memory", operator: "Gt", values: ["40959"]},
		]}]
	}
}

"the gpu page's re-index takes a MIG slice through its job template": test.#TraitRender & _trait & {
	_page: _gpuPage
	_ci:   1
	expect: output: spec: jobTemplate: spec: template: spec: containers: [{name: "reindex", resources: limits: {"nvidia.com/mig-1g.10gb": 1} @exact()}]
}

"the gpu-claim page's batch pods each claim an H100": test.#TraitRender & _trait & {
	_page: _gpu_claimPage
	expect: {
		outputs: claim: {
			kind: "ResourceClaimTemplate"
			metadata: name: "llm-batch-gpu"
			spec: spec: devices: requests: [{exactly: {count: 1, selectors: [{cel: expression: #"device.attributes["gpu.nvidia.com"].productName in ["NVIDIA H100 80GB HBM3"]"#}]}}]
		}
		output: spec: template: spec: resourceClaims: [{name: "gpu", resourceClaimTemplateName: "llm-batch-gpu"}]
	}
}

"the driver page's H100 pool runs open modules": test.#ComponentRender & _comp & {
	_page: _driverPage
	expect: output: spec: {version: "580.95.05", kernelModuleType: "open", nodeSelector: "nvidia.com/gpu.product": "NVIDIA-H100-80GB-HBM3"}
}

"the driver page's A10 pool runs 570": test.#ComponentRender & _comp & {
	_page: _driverPage
	_i:    1
	expect: output: spec: {version: "570.195.03", kernelModuleType: "auto", nodeSelector: "nvidia.com/gpu.product": "NVIDIA-A10"}
}
