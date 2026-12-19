// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "../crates/llm-d/v1alpha1/definitions/" + strings.TrimPrefix(_c.type, "llm-d/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name, appNamespace: _page.metadata.namespace, clusterVersion: {major: "1", minor: 35, gitVersion: "v1.35.0", platform: "linux/arm64"}}
	parameter: [if _c.properties != _|_ {_c.properties}, {}][0]
	// The router chart's render, as llm-d-router-standalone renders the pool.
	mocks: "vela/helm": "#Render": $returns: resources: [{apiVersion: "inference.networking.k8s.io/v1", kind: "InferencePool", metadata: {name: _c.name, namespace: _page.metadata.namespace}}]
}

// A fragment shows one component of an Application, or its properties: each is rendered as a model-server.
_fragment: {
	_props:     _
	definition: "../crates/llm-d/v1alpha1/definitions/model-server"
	context: {name: "qwen-servers", namespace: "ml", clusterVersion: {major: "1", minor: 35, gitVersion: "v1.35.0", platform: "linux/arm64"}}
	parameter: _props
}

_indexPoolPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: chat
	  namespace: ml
	spec:
	  components:
	    - name: qwen
	      type: llm-d/v1alpha1/inference-pool
	    - name: qwen-sim
	      type: llm-d/v1alpha1/model-server
	      properties:
	        pool: qwen
	        engine: simulator
	        servedName: Qwen/Qwen2.5-0.5B-Instruct
	        replicas: 2
	"""#)

_indexVLLMFragment: yaml.Unmarshal(#"""
	    - name: qwen-vllm
	      type: llm-d/v1alpha1/model-server
	      properties:
	        pool: qwen
	        engine: vllm
	        gpus: 1
	        model:
	          huggingFace:
	            id: Qwen/Qwen2.5-0.5B-Instruct
	"""#)

_indexPDPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: chat-pd
	  namespace: ml
	spec:
	  components:
	    - name: qwen-pd
	      type: llm-d/v1alpha1/inference-pool
	      properties:
	        scheduling: prefill-decode
	    - name: qwen-pd-servers
	      type: llm-d/v1alpha1/model-server
	      properties:
	        pool: qwen-pd
	        engine: simulator
	        disaggregation:
	          prefill:
	            replicas: 2
	          decode:
	            replicas: 1
	"""#)

_modelsHFPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: llama
	  namespace: ml
	spec:
	  components:
	    - name: llama
	      type: llm-d/v1alpha1/inference-pool
	    - name: llama-servers
	      type: llm-d/v1alpha1/model-server
	      properties:
	        pool: llama
	        gpus: 1
	        model:
	          huggingFace:
	            id: meta-llama/Llama-3.1-8B-Instruct
	            token:
	              secret: hf-token
	        vllm:
	          maxModelLen: 8192
	"""#)

_modelsVolumeFragment: yaml.Unmarshal(#"""
	    - name: qwen-servers
	      type: llm-d/v1alpha1/model-server
	      properties:
	        pool: qwen
	        engine: vllm-cpu
	        model:
	          volume:
	            claim: models
	            path: qwen2.5-0.5b-instruct
	        servedName: qwen
	"""#)

_modelsImageFragment: yaml.Unmarshal(#"""
	    - name: qwen-servers
	      type: llm-d/v1alpha1/model-server
	      properties:
	        pool: qwen
	        gpus: 1
	        model:
	          image:
	            reference: registry.example.com/models/qwen:2.5-0.5b
	        servedName: qwen
	"""#)

_modelsRemoteCodeFragment: yaml.Unmarshal(#"""
	        model:
	          huggingFace:
	            id: microsoft/Phi-3-mini-4k-instruct
	        trustRemoteCode: true
	        trustRemoteCodeFor: microsoft/Phi-3-mini-4k-instruct
	"""#)

_gatewayPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: inference-gateway
	  namespace: envoy-gateway-system
	spec:
	  components:
	    - name: inference
	      type: gateway-api/v1alpha1/gateway
	      properties:
	        gatewayClassName: envoy-gateway
	        listeners:
	          - name: http
	            port: 80
	            protocol: HTTP
	            allowedNamespaces: All
	"""#)

_gatewayPoolPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: chat
	  namespace: ml
	spec:
	  components:
	    - name: qwen
	      type: llm-d/v1alpha1/inference-pool
	      properties:
	        mode: gateway
	        gatewayNamespace: envoy-gateway-system
	    - name: qwen-sim
	      type: llm-d/v1alpha1/model-server
	      properties:
	        pool: qwen
	        engine: simulator
	        servedName: Qwen/Qwen2.5-0.5B-Instruct
	        gatewayNamespace: envoy-gateway-system
	    - name: qwen-route
	      type: k8s-objects
	      properties:
	        objects:
	          - apiVersion: gateway.networking.k8s.io/v1
	            kind: HTTPRoute
	            metadata:
	              name: qwen
	            spec:
	              parentRefs:
	                - name: inference
	                  namespace: envoy-gateway-system
	              rules:
	                - matches:
	                    - path:
	                        type: PathPrefix
	                        value: /
	                  backendRefs:
	                    - group: inference.networking.k8s.io
	                      kind: InferencePool
	                      name: qwen
	                  timeouts:
	                    request: 300s
	"""#)

_poolPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: assistant
	  namespace: ml
	spec:
	  components:
	    - name: assistant
	      type: llm-d/v1alpha1/inference-pool
	      properties:
	        scheduling: prefix-cache
	        objectives:
	          - name: interactive
	            priority: 10
	          - name: batch
	            priority: -1
	"""#)

_serverPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: chat-cpu
	  namespace: ml
	spec:
	  components:
	    - name: qwen-cpu
	      type: llm-d/v1alpha1/model-server
	      properties:
	        pool: qwen
	        engine: vllm-cpu
	        replicas: 2
	        model:
	          huggingFace:
	            id: Qwen/Qwen2.5-0.5B-Instruct
	        vllm:
	          maxModelLen: 4096
	          cpuKVCacheGiB: 4
	        resources:
	          cpu: "4"
	          memory: 8Gi
	"""#)

"index page: a standalone pool": test.#ComponentRender & _comp & {
	_page: _indexPoolPage
	expect: {
		output: {kind: "InferencePool", metadata: annotations: {"llm-d.ai/mode": "standalone", "llm-d.ai/scheduling": "load-aware"}}
		calls: "vela/helm": "#Render": [{$params: chart: source: "oci://ghcr.io/llm-d/charts/llm-d-router-standalone"}]
	}
}

"index page: two simulators in it, answering as Qwen": test.#ComponentRender & _comp & {
	_page: _indexPoolPage
	_i:    1
	expect: output: {
		kind: "Deployment"
		spec: {
			replicas: 2
			template: {
				metadata: labels: "llm-d.ai/pool": "qwen"
				spec: containers: [{image: =~"llm-d-inference-sim", args: ["--port=8000", "--model=Qwen/Qwen2.5-0.5B-Instruct", _, _, _]}]
			}
		}
	}
}

"index page: vLLM on a GPU in place of the simulator": test.#ComponentRender & _fragment & {
	_props: _indexVLLMFragment[0].properties
	expect: output: spec: template: spec: containers: [{
		args: ["Qwen/Qwen2.5-0.5B-Instruct", "--port=8000", "--served-model-name=Qwen/Qwen2.5-0.5B-Instruct", _, "--tensor-parallel-size=1"] @exact()
		resources: requests: "nvidia.com/gpu": 1
	}]
}

"index page: a prefill/decode pool": test.#ComponentRender & _comp & {
	_page: _indexPDPage
	expect: calls: "vela/helm": "#Render": [{$params: values: router: epp: pluginsConfigFile: "prefill-decode.yaml"}]
}

"index page: its servers split into two prefill and one decode": test.#ComponentRender & _comp & {
	_page: _indexPDPage
	_i:    1
	expect: output: {
		kind: "DisaggregatedSet"
		spec: {
			roles: [{name: "prefill", spec: replicas: 2}, {name: "decode", spec: replicas: 1}] @exact()
		}
	}
}

"models page: a gated Llama, its token from hf-token": test.#ComponentRender & _comp & {
	_page: _modelsHFPage
	_i:    1
	expect: output: spec: template: spec: containers: [{
		args: ["meta-llama/Llama-3.1-8B-Instruct", _, _, _, "--tensor-parallel-size=1", "--max-model-len=8192"] @exact()
		env: [{name: "HF_TOKEN", valueFrom: secretKeyRef: {name: "hf-token", key: "HF_TOKEN"}}, {name: "HF_HOME"}] @exact()
	}]
}

"models page: a model on the models claim": test.#ComponentRender & _fragment & {
	_props: _modelsVolumeFragment[0].properties
	expect: output: spec: template: spec: {
		containers: [{image: =~"vllm-openai-cpu", args: ["/models/qwen2.5-0.5b-instruct", "--port=8000", "--served-model-name=qwen", _] @exact()}]
		volumes: [_, _, {name: "model", persistentVolumeClaim: {claimName: "models", readOnly: true}}]
	}
}

"models page: a model in an OCI image": test.#ComponentRender & _fragment & {
	_props: _modelsImageFragment[0].properties
	expect: output: spec: template: spec: volumes: [_, _, {name: "model", image: reference: "registry.example.com/models/qwen:2.5-0.5b"}]
}

"models page: remote code, the model named twice": test.#ComponentRender & _fragment & {
	_props: _modelsRemoteCodeFragment & {pool: "phi"}
	expect: output: spec: template: spec: containers: [{args: ["microsoft/Phi-3-mini-4k-instruct", _, _, _, _, "--trust-remote-code"] @exact()}]
}

"gateway page: a pool in gateway mode, reached from envoy-gateway-system": test.#ComponentRender & _comp & {
	_page: _gatewayPoolPage
	expect: {
		calls: "vela/helm": "#Render": [{$params: chart: source: "oci://ghcr.io/llm-d/charts/llm-d-router-gateway"}]
		outputs: "qwen-epp-ingress": spec: ingress: [{from: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "envoy-gateway-system"}]}, _]
	}
}

"gateway page: its simulator, reached from envoy-gateway-system": test.#ComponentRender & _comp & {
	_page: _gatewayPoolPage
	_i:    1
	expect: outputs: "qwen-sim-ingress": spec: ingress: [{from: [_, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "envoy-gateway-system"}]}, _]
}

"inference-pool page: prefix-cache scheduling, interactive ahead of batch": test.#ComponentRender & _comp & {
	_page: _poolPage
	expect: calls: "vela/helm": "#Render": [{$params: values: router: {
		epp: pluginsConfigFile: "prefix-cache.yaml"
		inferenceObjectives: [{name: "interactive", priority: 10}, {name: "batch", priority: -1}] @exact()
	}}]
}

"model-server page: two CPU replicas, a 4096-token context and 4GiB of KV cache": test.#ComponentRender & _comp & {
	_page: _serverPage
	expect: output: spec: {
		replicas: 2
		template: spec: containers: [{
			args: ["Qwen/Qwen2.5-0.5B-Instruct", _, _, _, "--max-model-len=4096"] @exact()
			env: [_, {name: "VLLM_CPU_KVCACHE_SPACE", value: "4"}] @exact()
			resources: requests: {cpu: "4", memory: "8Gi"}
		}]
	}
}
