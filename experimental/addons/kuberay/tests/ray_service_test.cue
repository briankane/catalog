import "vela/test"

_service: {
	definition: "kuberay/v1alpha1/ray-service"
	context: {name: "fruit", namespace: "serve", appName: "fruit"}
}

_fruit: {
	name:        "fruit_app"
	importPath:  "fruit.deployment_graph"
	routePrefix: "/fruit"
	runtimeEnv: workingDir: "https://github.com/ray-project/test_dag/archive/e58e12a051b484b3ce5988685a91d4d0dbc4c1c2.zip"
}

"one Serve application on a cluster of its own, upgraded by a new cluster": test.#ComponentRender & _service & {
	parameter: applications: [_fruit]
	expect: output: {
		apiVersion: "ray.io/v1"
		kind:       "RayService"
		metadata: {name: "fruit", labels: "volcano.sh/queue-name"?: _|_}
		spec: {
			serveConfigV2: """
				applications:
				  - import_path: fruit.deployment_graph
				    name: fruit_app
				    route_prefix: /fruit
				    runtime_env:
				      working_dir: https://github.com/ray-project/test_dag/archive/e58e12a051b484b3ce5988685a91d4d0dbc4c1c2.zip

				"""
			upgradeStrategy: {type: "NewCluster"} @exact()
			rayClusterConfig: {
				rayVersion: "2.61.0"
				authOptions: {mode: "token"} @exact()
				headGroupSpec: template: metadata: {
					labels: {"app.oam.dev/component": "fruit", "app.oam.dev/name": "fruit"} @exact()
				}
			}
		} @exact()
	}
}

"an application's defaults: route /": test.#ComponentRender & _service & {
	parameter: applications: [{name: "app", importPath: "app:graph"}]
	expect: output: spec: serveConfigV2: """
		applications:
		  - import_path: app:graph
		    name: app
		    route_prefix: /

		"""
}

"args, deployments and pip reach Serve as written": test.#ComponentRender & _service & {
	parameter: applications: [{
		name:       "llm"
		importPath: "serve_app:app"
		args: model: "Qwen/Qwen2.5-0.5B"
		deployments: [{name: "LLM", num_replicas: 2, ray_actor_options: num_gpus: 1}]
		runtimeEnv: {pip: ["vllm"], envVars: HF_HOME: "/data/hf"}
	}]
	expect: output: spec: serveConfigV2: """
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
		    route_prefix: /
		    runtime_env:
		      env_vars:
		        HF_HOME: /data/hf
		      pip:
		        - vllm

		"""
}

"refuses two applications with one name": test.#ComponentRender & _service & {
	parameter: applications: [{name: "a", importPath: "a:x", routePrefix: "/a"}, {name: "a", importPath: "b:x", routePrefix: "/b"}]
	expect: error: =~"applications: a is named twice: each application needs a name of its own"
}

"refuses two applications on one route": test.#ComponentRender & _service & {
	parameter: applications: [{name: "a", importPath: "a:x"}, {name: "b", importPath: "b:x"}]
	expect: error: =~"applications: b takes route / from a: give each its own routePrefix"
}

"refuses authSecret with auth disabled, under cluster": test.#ComponentRender & _service & {
	parameter: {applications: [{name: "a", importPath: "a:x"}], cluster: {auth: "disabled", authSecret: "ray-token"}}
	expect: error: =~"cluster.authSecret holds the token auth token asks for"
}

"refuses a service with no applications": test.#ComponentRender & _service & {
	parameter: applications: []
	expect: error: =~"applications"
}

"upgrade None changes the cluster in place, with no new one": test.#ComponentRender & _service & {
	parameter: {applications: [_fruit], upgrade: "None"}
	expect: output: spec: {
		upgradeStrategy: {type: "None"} @exact()
	}
}

"upgrade Incremental moves traffic step by step through a Gateway": test.#ComponentRender & _service & {
	parameter: {
		applications: [_fruit]
		upgrade: "Incremental"
		incremental: {gatewayRef: {name: "serve", namespace: "gateways"}, stepSizePercent: 20, intervalSeconds: 30}
	}
	expect: output: spec: {
		upgradeStrategy: {
			type: "NewClusterWithIncrementalUpgrade"
			clusterUpgradeOptions: {
				gatewayRef: {name: "serve", namespace: "gateways"} @exact()
				stepSizePercent: 20
				intervalSeconds: 30
				maxSurgePercent: 100
			} @exact()
		} @exact()
	}
}

"refuses Incremental with no Gateway": test.#ComponentRender & _service & {
	parameter: {applications: [_fruit], upgrade: "Incremental"}
	expect: error: =~"upgrade Incremental moves traffic through a Gateway: set incremental.gatewayRef, stepSizePercent and intervalSeconds"
}

"refuses a step bigger than the surge": test.#ComponentRender & _service & {
	parameter: {
		applications: [_fruit]
		upgrade: "Incremental"
		incremental: {gatewayRef: name: "serve", stepSizePercent: 50, intervalSeconds: 30, maxSurgePercent: 25}
	}
	expect: error: =~"incremental.stepSizePercent 50 is above maxSurgePercent 25"
}

"refuses incremental settings on another upgrade": test.#ComponentRender & _service & {
	parameter: {applications: [_fruit], incremental: {gatewayRef: name: "serve", stepSizePercent: 20, intervalSeconds: 30}}
	expect: error: =~"incremental only applies to upgrade Incremental"
}

"the service's cluster takes the ray-cluster component's settings": test.#ComponentRender & _service & {
	parameter: {applications: [_fruit], cluster: {head: cpu: "2", workerGroups: [{name: "cpu", replicas: 2, maxReplicas: 2}]}}
	expect: output: spec: rayClusterConfig: {
		headGroupSpec: template: spec: containers: [{resources: limits: cpu: "2"}]
		workerGroupSpecs: [{groupName: "cpu", replicas: 2}]
	}
}

"never renders suspend or managedBy": test.#ComponentRender & _service & {
	parameter: applications: [_fruit]
	expect: output: spec: {suspend?: _|_, managedBy?: _|_}
}

// Status.
_apps: {
	fruit_app: {status: "RUNNING", serveDeploymentStatuses: {FruitMarket: status: "HEALTHY"}}
	math_app: {status: "RUNNING"}
}

"waiting before KubeRay reports on it": test.#ComponentStatus & _service & {
	parameter: applications: [_fruit]
	expect: {healthy: false, message: "Waiting for KubeRay"}
}

"ready, serving every application, with the serve service in the details": test.#ComponentStatus & _service & {
	parameter: applications: [_fruit]
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "NonZeroServeEndpoints", message: "Number of serve endpoints is greater than 0"}]
		numServeEndpoints: 2
		activeServiceStatus: {rayClusterName: "fruit-abc12", applicationStatuses: _apps}
	}
	expect: {
		healthy: true
		message: "Serving 2 applications on 2 endpoints"
		details: {
			state:        "Ready"
			applications: "fruit_app RUNNING, math_app RUNNING"
			endpoints:    "2"
			cluster:      "fruit-abc12"
			serveService: "fruit-serve-svc:8000"
		}
	}
}

"ready while an upgrade rolls a new cluster, saying so": test.#ComponentStatus & _service & {
	parameter: applications: [_fruit]
	observed: output: status: {
		conditions: [{type: "Ready", status: "True"}, {type: "UpgradeInProgress", status: "True", reason: "BothActivePendingClustersExist"}]
		numServeEndpoints: 1
		activeServiceStatus: applicationStatuses: fruit_app: status: "RUNNING"
		pendingServiceStatus: rayClusterName: "fruit-def34"
	}
	expect: {healthy: true, message: "Serving 1 application on 1 endpoint, upgrading to fruit-def34"}
}

"unhealthy while it starts, with KubeRay's message": test.#ComponentStatus & _service & {
	parameter: applications: [_fruit]
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Initializing", message: "RayService is initializing"}]
	expect: {healthy: false, message: "Not ready: RayService is initializing", details: state: "Not ready"}
}

"unhealthy naming an application that failed to deploy, and why": test.#ComponentStatus & _service & {
	parameter: applications: [_fruit]
	observed: output: status: {
		conditions: [{type: "Ready", status: "False", reason: "ZeroServeEndpoints", message: "Number of serve endpoints dropped to 0"}]
		activeServiceStatus: applicationStatuses: fruit_app: {status: "DEPLOY_FAILED", message: "ModuleNotFoundError: No module named 'fruit'"}
	}
	expect: {healthy: false, message: "Not ready: Number of serve endpoints dropped to 0; fruit_app DEPLOY_FAILED: ModuleNotFoundError: No module named 'fruit'"}
}
