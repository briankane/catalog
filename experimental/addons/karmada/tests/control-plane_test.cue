import "vela/test"

_cp: {
	definition: "karmada/v1alpha1/control-plane"
	context: {name: *"karmada" | string, namespace: "karmada-system", appName: "fleet", appNamespace: "vela-system"}
}

// What the addon's own control plane renders with its defaults, as addon_test.cue's hardening case has it: the two
// stay the same.
"renders what the addon runs for its own control plane": test.#ComponentRender & _cp & {
	expect: output: {
		apiVersion: "operator.karmada.io/v1alpha1"
		kind:       "Karmada"
		metadata: {name: "karmada", namespace: "karmada-system"}
		spec: {
			components: {
				etcd: local: {
					replicas: 1
					volumeData: volumeClaim: spec: {accessModes: ["ReadWriteOnce"], resources: requests: storage: "8Gi"} @exact()
				} @exact()
				karmadaAPIServer: {replicas: 1, serviceType: "ClusterIP"} @exact()
				karmadaAggregatedAPIServer: {replicas: 1, imageTag: "v1.19.2"} @exact()
				kubeControllerManager: {
					replicas: 1
					extraArgs: {
						controllers:                "namespace,garbagecollector,serviceaccount-token,ttl-after-finished,bootstrapsigner,tokencleaner,csrcleaner,csrsigning,clusterrole-aggregation"
						"cluster-signing-duration": "24h"
					} @exact()
				} @exact()
				karmadaControllerManager: {
					replicas: 1
					imageTag: "v1.19.2"
					extraArgs: controllers: "*,-agentcsrapproving"
					featureGates: Failover: false
				} @exact()
				karmadaScheduler: {
					replicas: 1
					imageTag: "v1.19.2"
					extraArgs: "enable-scheduler-estimator": "false"
					featureGates: Failover: false
				} @exact()
				karmadaWebhook: {replicas: 1, imageTag: "v1.19.2"} @exact()
				karmadaMetricsAdapter: {imageTag: "v1.19.2"} @exact()
			} @exact()
		} @exact()
	}
}

"exposes it on a load balancer, named in its certificate": test.#ComponentRender & _cp & {
	parameter: expose: {type: "LoadBalancer", host: "karmada.example.com"}
	expect: output: spec: components: karmadaAPIServer: {replicas: 1, serviceType: "LoadBalancer", certSANs: ["karmada.example.com"]} @exact()
}

"refuses a NodePort with no host": test.#ComponentRender & _cp & {
	parameter: expose: type: "NodePort"
	expect: error: =~"expose.type NodePort needs expose.host"
}

"pulls from a mirror": test.#ComponentRender & _cp & {
	parameter: registry: "mirror.example.com"
	expect: output: spec: privateRegistry: registry: "mirror.example.com"
}

"ready, naming the admin kubeconfig": test.#ComponentStatus & _cp & {
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: {healthy: true, message: "Ready: admin kubeconfig in Secret karmada-admin-config"}
}

"names the admin kubeconfig as the operator does for another name": test.#ComponentStatus & _cp & {
	context: name: "fleet"
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: message: "Ready: admin kubeconfig in Secret fleet-karmada-admin-config"
}

"not ready, with the operator's reason": test.#ComponentStatus & _cp & {
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Unready", message: "karmada-apiserver is not ready"}]
	expect: {healthy: false, message: "Not ready: karmada-apiserver is not ready"}
}

"starting until the operator reports": test.#ComponentStatus & _cp & {
	observed: output: {}
	expect: {healthy: false, message: "Starting: waiting for the Karmada operator"}
}
