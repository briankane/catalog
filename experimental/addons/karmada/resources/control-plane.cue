package main

// #ControlPlane is the Karmada resource the addon runs, as the crate's control-plane component renders it too: the
// two are kept the same by tests/control-plane_test.cue.
#ControlPlane: {
	name:      string
	namespace: string
	version:   string
	registry:  *"" | string
	etcd: {
		storage:       "pvc" | "emptyDir"
		size:          string
		storageClass?: string
		replicas:      int
	}
	replicas: int
	expose: {
		type:  string
		host?: string
	}
	clusterFailover:     bool
	agentCertificateTTL: string
	tolerations: *[] | [...{...}]
	priorityClassName?: string

	let Tag = "v\(version)"
	let E = etcd
	let R = replicas
	let X = expose

	// What every component carries.
	let Pods = {
		if len(tolerations) > 0 {"tolerations": tolerations}
		if priorityClassName != _|_ {"priorityClassName": priorityClassName}
	}
	output: {
		apiVersion: "operator.karmada.io/v1alpha1"
		kind:       "Karmada"
		metadata: {"name": name, "namespace": namespace}
		spec: {
			if registry != "" {privateRegistry: "registry": registry}
			components: {
				etcd: local: Pods & {
					replicas: E.replicas
					if E.storage == "pvc" {
						volumeData: volumeClaim: spec: {
							accessModes: ["ReadWriteOnce"]
							resources: requests: storage: E.size
							if E.storageClass != _|_ {storageClassName: E.storageClass}
						}
					}
					if E.storage == "emptyDir" {
						volumeData: emptyDir: {}
					}
				}
				karmadaAPIServer: Pods & {
					"replicas":  R
					serviceType: X.type
					if X.host != _|_ {certSANs: [X.host]}
				}
				karmadaAggregatedAPIServer: Pods & {"replicas": R, imageTag: Tag}
				// Upstream's controllers and tokencleaner, which deletes join tokens once they run out. The signer caps
				// every certificate it issues at the agents' lifetime.
				kubeControllerManager: Pods & {
					"replicas": R
					extraArgs: {
						controllers:                "namespace,garbagecollector,serviceaccount-token,ttl-after-finished,bootstrapsigner,tokencleaner,csrcleaner,csrsigning,clusterrole-aggregation"
						"cluster-signing-duration": agentCertificateTTL
					}
				}
				// The agents' CSRs are the addon registrar's to approve, not Karmada's own approver's.
				karmadaControllerManager: Pods & {
					"replicas": R
					imageTag:   Tag
					extraArgs: controllers: "*,-agentcsrapproving"
					featureGates: Failover: clusterFailover
				}
				// Members in pull mode report no credentials, which the scheduler estimator would need.
				karmadaScheduler: Pods & {
					"replicas": R
					imageTag:   Tag
					extraArgs: "enable-scheduler-estimator": "false"
					featureGates: Failover:                  clusterFailover
				}
				karmadaWebhook: Pods & {"replicas": R, imageTag: Tag}
				karmadaMetricsAdapter: Pods & {imageTag: Tag}
			}
		}
	}
}
