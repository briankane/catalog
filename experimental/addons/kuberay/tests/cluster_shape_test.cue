import "vela/test"

// The three components carry one cluster shape each: from the same input they render the same RayCluster spec, which
// this file holds whole.
_shapeIn: {
	rayVersion: "2.61.0"
	image:      "rayproject/ray:2.61.0-py312-cpu"
	head: {cpu: "1", memory: "2Gi", rayStartParams: "num-cpus": "0"}
	workerGroups: [{name: "cpu", replicas: 1, maxReplicas: 3, cpu: "500m", memory: "1Gi"}, {name: "gpu", replicas: 0, maxReplicas: 1, gpu: 1, tolerations: [{key: "nvidia.com/gpu", operator: "Exists"}]}]
	env: [{name: "A", value: "1"}]
	volumes: [{name: "data", mountPath: "/data", claim: "datasets"}]
	autoscaling: idleTimeoutSeconds: 30
	authSecret: "ray-token"
	imagePullSecrets: ["mirror"]
	serviceAccountName: "ray"
}

_shape: {
	rayVersion: "2.61.0"
	authOptions: {mode: "token", secretName: "ray-token"} @exact()
	enableInTreeAutoscaling: true
	autoscalerOptions: {version: "v2", idleTimeoutSeconds: 30, upscalingMode: "Default"} @exact()
	headGroupSpec: {
		serviceType: "ClusterIP"
		rayStartParams: {"num-cpus": "0"} @exact()
		template: {
			metadata: {labels: {"app.oam.dev/component": "c", "app.oam.dev/name": "app"} @exact()} @exact()
			spec: {
				containers: [{
					@exact()
					name:  "ray-head"
					image: "rayproject/ray:2.61.0-py312-cpu"
					ports: [{@exact(), name: "gcs-server", containerPort: 6379, protocol: "TCP"}, {@exact(), name: "dashboard", containerPort: 8265, protocol: "TCP"}, {@exact(), name: "client", containerPort: 10001, protocol: "TCP"}, {@exact(), name: "metrics", containerPort: 8080, protocol: "TCP"}, {@exact(), name: "as-metrics", containerPort: 44217, protocol: "TCP"}, {@exact(), name: "dash-metrics", containerPort: 44227, protocol: "TCP"}, {@exact(), name: "serve", containerPort: 8000, protocol: "TCP"}] @exact()
					resources: {requests: {cpu: "1", memory: "2Gi"} @exact(), limits: {cpu: "1", memory: "2Gi"} @exact()} @exact()
					env: [{@exact(), name: "A", value: "1"}] @exact()
					volumeMounts: [{@exact(), name: "data", mountPath: "/data"}] @exact()
				}] @exact()
				volumes: [{@exact(), name: "data", persistentVolumeClaim: {claimName: "datasets"} @exact()}] @exact()
				imagePullSecrets: [{@exact(), name: "mirror"}] @exact()
				serviceAccountName: "ray"
			} @exact()
		} @exact()
	} @exact()
	workerGroupSpecs: [{
		@exact()
		groupName:   "cpu"
		replicas:    1
		minReplicas: 0
		maxReplicas: 3
		rayStartParams: {} @exact()
		template: {
			metadata: {labels: {"app.oam.dev/component": "c", "app.oam.dev/name": "app"} @exact()} @exact()
			spec: {
				containers: [{
					@exact()
					name:  "ray-worker"
					image: "rayproject/ray:2.61.0-py312-cpu"
					resources: {requests: {cpu: "500m", memory: "1Gi"} @exact(), limits: {cpu: "500m", memory: "1Gi"} @exact()} @exact()
					env: [{@exact(), name: "A", value: "1"}] @exact()
					volumeMounts: [{@exact(), name: "data", mountPath: "/data"}] @exact()
				}] @exact()
				volumes: [{@exact(), name: "data", persistentVolumeClaim: {claimName: "datasets"} @exact()}] @exact()
				imagePullSecrets: [{@exact(), name: "mirror"}] @exact()
				serviceAccountName: "ray"
			} @exact()
		} @exact()
	}, {
		@exact()
		groupName:   "gpu"
		replicas:    0
		minReplicas: 0
		maxReplicas: 1
		rayStartParams: {} @exact()
		template: {
			metadata: {labels: {"app.oam.dev/component": "c", "app.oam.dev/name": "app"} @exact()} @exact()
			spec: {
				containers: [{
					@exact()
					name:  "ray-worker"
					image: "rayproject/ray:2.61.0-py312-cpu"
					resources: {requests: {cpu: "1", memory: "2Gi"} @exact(), limits: {cpu: "1", memory: "2Gi", "nvidia.com/gpu": 1} @exact()} @exact()
					env: [{@exact(), name: "A", value: "1"}] @exact()
					volumeMounts: [{@exact(), name: "data", mountPath: "/data"}] @exact()
				}] @exact()
				volumes: [{@exact(), name: "data", persistentVolumeClaim: {claimName: "datasets"} @exact()}] @exact()
				imagePullSecrets: [{@exact(), name: "mirror"}] @exact()
				serviceAccountName: "ray"
				tolerations: [{@exact(), key: "nvidia.com/gpu", operator: "Exists"}] @exact()
			} @exact()
		} @exact()
	}] @exact()
}

_ctx: context: {name: "c", namespace: "ml", appName: "app"}

"ray-cluster renders the shared cluster shape": test.#ComponentRender & _ctx & {
	definition: "kuberay/v1alpha1/ray-cluster"
	parameter:  _shapeIn
	expect: output: {
		spec: _shape @exact()
	}
}

"ray-job renders the same cluster from the same input": test.#ComponentRender & _ctx & {
	definition: "kuberay/v1alpha1/ray-job"
	parameter: {entrypoint: "python x.py", cluster: _shapeIn}
	expect: output: spec: {
		rayClusterSpec: _shape @exact()
	}
}

"ray-service renders the same cluster from the same input": test.#ComponentRender & _ctx & {
	definition: "kuberay/v1alpha1/ray-service"
	parameter: {applications: [{name: "a", importPath: "a:app"}], cluster: _shapeIn}
	expect: output: spec: {
		rayClusterConfig: _shape @exact()
	}
}
