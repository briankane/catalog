// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_lwsPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: llama-405b
	  namespace: ml-team
	spec:
	  components:
	    - name: llama
	      type: leaderworkerset/v1alpha1/leader-worker-set
	      properties:
	        replicas: 2
	        size: 2
	        image: vllm/vllm-openai:v0.34.0
	        gpus: 8
	        sharedMemory: 15Gi
	        startupPolicy: LeaderReady
	        env:
	          - name: HF_TOKEN
	            secret:
	              name: hf-token
	              key: HF_TOKEN
	        leader:
	          command: ["sh", "-c"]
	          args:
	            - ray start --head --port=6379 && vllm serve meta-llama/Llama-3.1-405B-Instruct --tensor-parallel-size 8 --pipeline-parallel-size 2
	        command: ["sh", "-c"]
	        args:
	          - ray start --address=$(LWS_LEADER_ADDRESS):6379 --block
	        ports:
	          - port: 8000
	            name: http
	        service:
	          port: 8000
	"""#)

"leader-worker-set page: two groups of two 8-GPU pods, Ray head on the leader, the token from a Secret": test.#ComponentRender & {
	let C = _lwsPage.spec.components[0]
	definition: C.type
	context: {name: C.name, namespace: "ml-team", appName: "llama-405b", appNamespace: "ml-team"}
	parameter: C.properties
	expect: {
		output: spec: {
			replicas:      2
			startupPolicy: "LeaderReady"
			leaderWorkerTemplate: {
				size: 2
				leaderTemplate: spec: containers: [{
					args: [=~"^ray start --head"]
					env: [{name: "HF_TOKEN", valueFrom: secretKeyRef: {name: "hf-token", key: "HF_TOKEN"}}]
					resources: limits: "nvidia.com/gpu": 8
				}]
				workerTemplate: spec: {
					containers: [{args: [=~"LWS_LEADER_ADDRESS"]}]
					volumes: [{name: "dshm", emptyDir: {medium: "Memory", sizeLimit: "15Gi"}}]
				}
			}
		}
		outputs: service: spec: ports: [{port: 8000, targetPort: 8000}]
	}
}

_guidePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: echo-groups
	  namespace: ml-team
	spec:
	  components:
	    - name: echo
	      type: leaderworkerset/v1alpha1/leader-worker-set
	      properties:
	        replicas: 2
	        size: 3
	        image: busybox:1.37
	        command: ["sh", "-c", "echo worker $LWS_WORKER_INDEX of $LWS_GROUP_SIZE, leader $LWS_LEADER_ADDRESS; sleep infinity"]
	"""#)

"guide: two groups of three busybox pods": test.#ComponentRender & {
	let C = _guidePage.spec.components[0]
	definition: C.type
	context: {name: C.name, namespace: "ml-team", appName: "echo-groups", appNamespace: "ml-team"}
	parameter: C.properties
	expect: output: spec: {
		replicas: 2
		leaderWorkerTemplate: {
			size:          3
			restartPolicy: "RecreateGroupOnPodRestart"
			workerTemplate: spec: containers: [{image: "busybox:1.37", command: ["sh", "-c", =~"LWS_LEADER_ADDRESS"]}]
		}
	}
}
