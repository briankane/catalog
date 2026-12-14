// Each case renders the YAML a docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_gpuLab: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ray-gpu
	  namespace: ray
	spec:
	  components:
	    - name: gpu-lab
	      type: kuberay/v1alpha1/ray-cluster
	      properties:
	        image: rayproject/ray:2.61.0-gpu
	        head:
	          cpu: "2"
	          memory: 8Gi
	        workerGroups:
	          - name: gpu
	            replicas: 0
	            maxReplicas: 4
	            cpu: "4"
	            memory: 16Gi
	            gpu: 1
	            tolerations:
	              - key: nvidia.com/gpu
	                operator: Exists
	                effect: NoSchedule
	        autoscaling:
	          idleTimeoutSeconds: 300
	  policies:
	    - name: ray-workers-once
	      type: apply-once
	      properties:
	        enable: true
	        rules:
	          - selector:
	              componentNames: ["gpu-lab"]
	            strategy:
	              affect: onStateKeep
	              path: ["spec.workerGroupSpecs"]
	"""#)

"the ray-cluster page's GPU cluster renders: GPU workers from none to four, tolerating the taint": test.#ComponentRender & {
	_c:         _gpuLab.spec.components[0]
	definition: "kuberay/v1alpha1/ray-cluster"
	context: {name: _c.name, namespace: _gpuLab.metadata.namespace, appName: _gpuLab.metadata.name}
	parameter: _c.properties
	expect: output: spec: {
		enableInTreeAutoscaling: true
		autoscalerOptions: idleTimeoutSeconds: 300
		workerGroupSpecs: [{groupName: "gpu", replicas: 0, minReplicas: 0, maxReplicas: 4, template: spec: {
			containers: [{image: "rayproject/ray:2.61.0-gpu", resources: limits: "nvidia.com/gpu": 1}]
			tolerations: [{key: "nvidia.com/gpu", operator: "Exists", effect: "NoSchedule"}]
		}}]
	}
}

// The ray-cluster page's apply-once policy names the component: a mismatch fails the file's load.
_gpuLabPolicy: {
	_p: _gpuLab.spec.policies[0]
	_p: {type: "apply-once", properties: rules: [{selector: componentNames: [_gpuLab.spec.components[0].name], strategy: path: ["spec.workerGroupSpecs"]}]}
}

_train: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ray-batch
	  namespace: ray
	spec:
	  components:
	    - name: train
	      type: kuberay/v1alpha1/ray-job
	      properties:
	        entrypoint: python train.py --epochs 3
	        runtimeEnv:
	          workingDir: https://github.com/example/jobs/archive/main.zip
	          pip: ["torch==2.9.0", "datasets"]
	        activeDeadlineSeconds: 3600
	        cluster:
	          workerGroups:
	            - name: cpu
	              replicas: 2
	              cpu: "2"
	              memory: 4Gi
	"""#)

"the ray-job page's job renders: its code and packages as Ray's runtime environment": test.#ComponentRender & {
	_c:         _train.spec.components[0]
	definition: "kuberay/v1alpha1/ray-job"
	context: {name: _c.name, namespace: _train.metadata.namespace, appName: _train.metadata.name}
	parameter: _c.properties
	expect: output: spec: {
		entrypoint:            "python train.py --epochs 3"
		activeDeadlineSeconds: 3600
		runtimeEnvYAML: """
			pip:
			  - torch==2.9.0
			  - datasets
			working_dir: https://github.com/example/jobs/archive/main.zip

			"""
		rayClusterSpec: workerGroupSpecs: [{groupName: "cpu", replicas: 2}]
	}
}

_llm: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: llm
	  namespace: serve
	spec:
	  components:
	    - name: llm
	      type: kuberay/v1alpha1/ray-service
	      properties:
	        image: rayproject/ray:2.61.0-gpu
	        applications:
	          - name: llm
	            importPath: serve_app:app
	            routePrefix: /v1
	            args:
	              model: Qwen/Qwen2.5-0.5B
	            deployments:
	              - name: LLM
	                num_replicas: 2
	                ray_actor_options:
	                  num_gpus: 1
	            runtimeEnv:
	              workingDir: https://github.com/example/serve/archive/main.zip
	              pip: ["vllm"]
	        cluster:
	          workerGroups:
	            - name: gpu
	              replicas: 2
	              cpu: "4"
	              memory: 16Gi
	              gpu: 1
	"""#)

"the ray-service page's model renders: its args, deployments and packages in Serve's config": test.#ComponentRender & {
	_c:         _llm.spec.components[0]
	definition: "kuberay/v1alpha1/ray-service"
	context: {name: _c.name, namespace: _llm.metadata.namespace, appName: _llm.metadata.name}
	parameter: _c.properties
	expect: output: spec: {
		serveConfigV2: """
			applications:
			  - args:
			      model: Qwen/Qwen2.5-0.5B
			    deployments:
			      - name: LLM
			        num_replicas: 2
			        ray_actor_options:
			          num_gpus: 1
			    import_path: serve_app:app
			    name: llm
			    route_prefix: /v1
			    runtime_env:
			      pip:
			        - vllm
			      working_dir: https://github.com/example/serve/archive/main.zip

			"""
		rayClusterConfig: workerGroupSpecs: [{groupName: "gpu", replicas: 2}]
	}
}

_pipeline: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ray-pipeline
	  namespace: ray
	spec:
	  components:
	    - name: pi
	      type: kuberay/v1alpha1/ray-job
	      properties:
	        entrypoint: python -c "import ray; ray.init(); print(ray.cluster_resources())"
	  workflow:
	    steps:
	      - name: run
	        type: apply-component
	        properties:
	          component: pi
	      - name: wait-for-pi
	        type: kuberay/v1alpha1/wait
	        timeout: 1h
	        properties:
	          name: pi
	        outputs:
	          - name: pi-job
	            valueFrom: result.jobId
	      - name: notify
	        type: print-message-in-status
	        inputs:
	          - from: pi-job
	            parameterKey: message
	"""#)

"the wait page's job renders": test.#ComponentRender & {
	_c:         _pipeline.spec.components[0]
	definition: "kuberay/v1alpha1/ray-job"
	context: {name: _c.name, namespace: _pipeline.metadata.namespace, appName: _pipeline.metadata.name}
	parameter: _c.properties
	expect: output: spec: entrypoint: "python -c \"import ray; ray.init(); print(ray.cluster_resources())\""
}

"the wait page's step lets the workflow on once the job succeeds": test.#WorkflowStepExec & {
	definition: "kuberay/v1alpha1/wait"
	crds: ["crds/kuberay.yaml"]
	context: namespace: _pipeline.metadata.namespace
	parameter: _pipeline.spec.workflow.steps[1].properties
	resources: [{
		apiVersion: "ray.io/v1"
		kind:       "RayJob"
		metadata: {name: "pi", namespace: "ray"}
		spec: entrypoint: "python -c \"import ray; ray.init(); print(ray.cluster_resources())\""
		status: {jobDeploymentStatus: "Complete", jobStatus: "SUCCEEDED", jobId: "pi-8hx2n"}
	}]
	expect: phase: "succeeded"
}

_lab: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ray-lab
	  namespace: ray
	spec:
	  components:
	    - name: lab
	      type: kuberay/v1alpha1/ray-cluster
	      properties:
	        head:
	          cpu: "1"
	          memory: 2Gi
	        workerGroups:
	          - name: cpu
	            replicas: 1
	            maxReplicas: 4
	            cpu: "1"
	            memory: 1Gi
	        autoscaling: {}
	"""#)

"the guide's Ray cluster renders: one worker, up to four under the autoscaler": test.#ComponentRender & {
	_c:         _lab.spec.components[0]
	definition: "kuberay/v1alpha1/ray-cluster"
	context: {name: _c.name, namespace: _lab.metadata.namespace, appName: _lab.metadata.name}
	parameter: _c.properties
	expect: output: spec: {
		enableInTreeAutoscaling: true
		workerGroupSpecs: [{groupName: "cpu", replicas: 1, minReplicas: 0, maxReplicas: 4}]
	}
}

_pi: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ray-batch
	  namespace: ray
	spec:
	  components:
	    - name: hello
	      type: kuberay/v1alpha1/ray-job
	      properties:
	        entrypoint: python -c "import ray; ray.init(); print(ray.cluster_resources())"
	        cluster:
	          workerGroups:
	            - name: cpu
	              cpu: "1"
	              memory: 1Gi
	"""#)

"the guide's batch job renders": test.#ComponentRender & {
	_c:         _pi.spec.components[0]
	definition: "kuberay/v1alpha1/ray-job"
	context: {name: _c.name, namespace: _pi.metadata.namespace, appName: _pi.metadata.name}
	parameter: _c.properties
	expect: output: spec: {shutdownAfterJobFinishes: true, rayClusterSpec: workerGroupSpecs: [{groupName: "cpu"}]}
}

_fruit: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: fruit
	  namespace: ray
	spec:
	  components:
	    - name: fruit
	      type: kuberay/v1alpha1/ray-service
	      properties:
	        applications:
	          - name: fruit_app
	            importPath: fruit.deployment_graph
	            routePrefix: /fruit
	            runtimeEnv:
	              workingDir: https://github.com/ray-project/test_dag/archive/e58e12a051b484b3ce5988685a91d4d0dbc4c1c2.zip
	            deployments:
	              - name: MangoStand
	                user_config:
	                  price: 3
	                ray_actor_options:
	                  num_cpus: 0.1
	              - name: OrangeStand
	                user_config:
	                  price: 2
	                ray_actor_options:
	                  num_cpus: 0.1
	              - name: PearStand
	                user_config:
	                  price: 1
	                ray_actor_options:
	                  num_cpus: 0.1
	              - name: FruitMarket
	                ray_actor_options:
	                  num_cpus: 0.1
	        cluster:
	          workerGroups:
	            - name: cpu
	              cpu: "1"
	              memory: 2Gi
	"""#)

"the guide's Serve application renders": test.#ComponentRender & {
	_c:         _fruit.spec.components[0]
	definition: "kuberay/v1alpha1/ray-service"
	context: {name: _c.name, namespace: _fruit.metadata.namespace, appName: _fruit.metadata.name}
	parameter: _c.properties
	expect: output: spec: serveConfigV2: =~"import_path: fruit.deployment_graph"
}

_models: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ray-models
	  namespace: ray
	spec:
	  components:
	    - name: train
	      type: kuberay/v1alpha1/ray-job
	      properties:
	        entrypoint: python train.py --out /models
	        runtimeEnv:
	          workingDir: https://github.com/example/jobs/archive/main.zip
	        cluster:
	          volumes:
	            - name: models
	              mountPath: /models
	              newClaim:
	                name: models
	                size: 10Gi
	    - name: predict
	      type: kuberay/v1alpha1/ray-service
	      properties:
	        applications:
	          - name: predict
	            importPath: serve_model:app
	            runtimeEnv:
	              workingDir: https://github.com/example/jobs/archive/main.zip
	        cluster:
	          volumes:
	            - name: models
	              mountPath: /models
	              readOnly: true
	              claim: models
	  workflow:
	    steps:
	      - name: train
	        type: apply-component
	        properties:
	          component: train
	      - name: wait-for-training
	        type: kuberay/v1alpha1/wait
	        timeout: 1h
	        properties:
	          name: train
	      - name: predict
	        type: apply-component
	        properties:
	          component: predict
	"""#)

"the guide's job makes the claim its model goes on, and the service only names it": test.#ComponentRender & {
	_c:         _models.spec.components[0]
	definition: "kuberay/v1alpha1/ray-job"
	context: {name: _c.name, namespace: _models.metadata.namespace, appName: _models.metadata.name}
	parameter: _c.properties
	expect: {
		output: spec: rayClusterSpec: headGroupSpec: template: spec: volumes: [{name: "models", persistentVolumeClaim: claimName: "models"}]
		outputs: {"claim-models": {kind: "PersistentVolumeClaim", spec: resources: requests: storage: "10Gi"}} @exact()
	}
}

"the guide's service mounts the job's claim and makes none": test.#ComponentRender & {
	_c:         _models.spec.components[1]
	definition: "kuberay/v1alpha1/ray-service"
	context: {name: _c.name, namespace: _models.metadata.namespace, appName: _models.metadata.name}
	parameter: _c.properties
	expect: {
		output: spec: rayClusterConfig: headGroupSpec: template: spec: volumes: [{name: "models", persistentVolumeClaim: claimName: "models"}]
		outputs: {} @exact()
	}
}

_monitored: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ray-batch
	  namespace: ray
	spec:
	  components:
	    - name: hello
	      type: kuberay/v1alpha1/ray-job
	      properties:
	        entrypoint: python -c "import ray; ray.init(); print(ray.cluster_resources())"
	        cluster:
	          authSecret: ray-token
	      traits:
	        - type: prometheus/v1alpha1/pod-monitor
	          properties:
	            port: metrics
	            podTargetLabels: ["ray.io/cluster"]
	            bearerToken:
	              secret: ray-token
	              key: auth_token
	    - name: hello-head-metrics
	      type: k8s-objects
	      properties:
	        objects:
	          - apiVersion: monitoring.coreos.com/v1
	            kind: PodMonitor
	            metadata:
	              name: hello-head
	            spec:
	              selector:
	                matchLabels:
	                  app.oam.dev/component: hello
	                  ray.io/node-type: head
	              podMetricsEndpoints:
	                - port: as-metrics
	                  authorization:
	                    type: Bearer
	                    credentials:
	                      name: ray-token
	                      key: auth_token
	                  relabelings:
	                    - sourceLabels: [__meta_kubernetes_pod_label_ray_io_cluster]
	                      targetLabel: ray_io_cluster
	                - port: dash-metrics
	                  authorization:
	                    type: Bearer
	                    credentials:
	                      name: ray-token
	                      key: auth_token
	                  relabelings:
	                    - sourceLabels: [__meta_kubernetes_pod_label_ray_io_cluster]
	                      targetLabel: ray_io_cluster
	"""#)

// The guide's monitors send the Secret the job names, and scrape the ports its pods name.
"the guide's monitored job renders: the Secret and the metrics ports its monitors scrape": test.#ComponentRender & {
	_c:         _monitored.spec.components[0]
	_trait:     _c.traits[0].properties
	_eps:       _monitored.spec.components[1].properties.objects[0].spec.podMetricsEndpoints
	definition: "kuberay/v1alpha1/ray-job"
	context: {name: _c.name, namespace: _monitored.metadata.namespace, appName: _monitored.metadata.name}
	parameter: _c.properties
	expect: output: spec: rayClusterSpec: {
		authOptions: {mode: "token", secretName: "ray-token"} @exact()
		authOptions: secretName: _trait.bearerToken.secret
		for e in _eps {authOptions: secretName: e.authorization.credentials.name}
		headGroupSpec: template: {
			metadata: labels: "app.oam.dev/component": _monitored.spec.components[1].properties.objects[0].spec.selector.matchLabels["app.oam.dev/component"]
			spec: containers: [{ports: [_, _, _, _, {name: _eps[0].port}, {name: _eps[1].port}, _]}]
		}
	}
}
