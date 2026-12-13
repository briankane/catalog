import "vela/test"

// KubeRay adds the dashboard port only to a head with no ports; without it a RayJob never submits ("dashboard port is
// not found"), so every component names it.
"a job's head names the dashboard port KubeRay submits through": test.#ComponentRender & {
	definition: "kuberay/v1alpha1/ray-job"
	context: {name: "pi", namespace: "ml", appName: "ray-batch"}
	parameter: entrypoint: "python /home/ray/samples/pi.py"
	expect: output: spec: rayClusterSpec: headGroupSpec: template: spec: containers: [{
		ports: [{name: "gcs-server", containerPort: 6379, protocol: "TCP"}, {name: "dashboard", containerPort: 8265, protocol: "TCP"}, {name: "client", containerPort: 10001, protocol: "TCP"}, {name: "metrics", containerPort: 8080, protocol: "TCP"}, {name: "as-metrics", containerPort: 44217, protocol: "TCP"}, {name: "dash-metrics", containerPort: 44227, protocol: "TCP"}, {name: "serve", containerPort: 8000, protocol: "TCP"}] @exact()
	}]
}

"a service's head names the same ports, Serve's among them": test.#ComponentRender & {
	definition: "kuberay/v1alpha1/ray-service"
	context: {name: "fruit", namespace: "serve", appName: "fruit"}
	parameter: applications: [{name: "fruit_app", importPath: "fruit.deployment_graph"}]
	expect: output: spec: rayClusterConfig: headGroupSpec: template: spec: containers: [{
		ports: [{name: "gcs-server", containerPort: 6379, protocol: "TCP"}, {name: "dashboard", containerPort: 8265, protocol: "TCP"}, {name: "client", containerPort: 10001, protocol: "TCP"}, {name: "metrics", containerPort: 8080, protocol: "TCP"}, {name: "as-metrics", containerPort: 44217, protocol: "TCP"}, {name: "dash-metrics", containerPort: 44227, protocol: "TCP"}, {name: "serve", containerPort: 8000, protocol: "TCP"}] @exact()
	}]
}
