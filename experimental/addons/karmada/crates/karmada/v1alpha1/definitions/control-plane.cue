"control-plane": {
	type:        "component"
	alias:       "Karmada Control Plane"
	description: "A further Karmada control plane, run by the addon's operator, hardened as the addon's own is. Only the addon's control plane gets the registrar, the guardrails and a KubeVela registration: this one's members join it by hand."
	attributes: {
		workload: {
			definition: {
				apiVersion: "operator.karmada.io/v1alpha1"
				kind:       "Karmada"
			}
			type: "karmadas.operator.karmada.io"
		}
		status: {
			healthPolicy: #"""
				$c: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				isHealth: len([for c in $c if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				$c: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				message: [
					if len($c) > 0 if $c[0].status == "True" {"Ready: admin kubeconfig in Secret \(context.name)\([if context.name =~ "karmada" {""}, "-karmada"][0])-admin-config"},
					if len($c) > 0 {"Not ready: \(*$c[0].message | $c[0].reason)"},
					"Starting: waiting for the Karmada operator",
				][0]
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=Karmada version, the control plane's images' tag
		// +ui:label=Karmada Version
		// +ui:placeholder=1.19.2
		version: *"1.19.2" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
		// +usage=Where the control plane keeps its state
		// +ui:label=Etcd
		etcd: {
			// +usage=pvc keeps etcd on a PersistentVolumeClaim; emptyDir is for tests only
			// +ui:label=Storage
			storage: *"pvc" | "emptyDir"
			// +usage=Size of each etcd member's claim
			// +ui:label=Size
			// +ui:type=Memory
			size: *"8Gi" | =~"^[0-9]+([KMGTPE]i)$"
			// +usage=StorageClass of the claims. Default: the cluster's default class
			// +ui:label=Storage Class
			// +ui:optionsFrom=storageClasses
			storageClass?: string
			// +usage=Etcd members: 1, or 3 to survive one being lost
			// +ui:advanced
			// +ui:label=Replicas
			replicas: *1 | 3
		}
		// +usage=Replicas of the API server, the controller managers, the scheduler and the webhook
		// +ui:advanced
		// +ui:label=Replicas
		replicas: *1 | int & >=1 & <=5
		// +usage=How members reach the API server
		// +ui:label=Expose
		expose: {
			// +usage=The API server Service's type
			// +ui:label=Type
			type: *"ClusterIP" | "NodePort" | "LoadBalancer"
			// +usage=The name or address members reach it at, which its certificate then names
			// +ui:label=Host
			// +ui:showWhen=type!=ClusterIP
			host?: =~"^[a-zA-Z0-9]([-.a-zA-Z0-9]*[a-zA-Z0-9])?$"
		}
		// +usage=Cluster failover: move every workload off a member that stays unhealthy
		// +ui:advanced
		// +ui:label=Cluster Failover
		clusterFailover: *false | bool
		// +usage=The most an agent certificate the control plane signs lasts
		// +ui:label=Agent Certificate TTL
		agentCertificateTTL: *"24h" | =~"^[0-9]+(m|h)$"
		// +usage=Registry to pull the control plane's images from, such as a mirror
		// +ui:advanced
		// +ui:label=Image Registry
		registry?: string
	}

	errs: [
		if parameter.expose.type != "ClusterIP" && parameter.expose.host == _|_ {
			"expose.type \(parameter.expose.type) needs expose.host, the name or address members reach the API server at"
		},
	]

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
	output: (#ControlPlane & {
		name:      context.name
		namespace: context.namespace
		version:   parameter.version
		if parameter.registry != _|_ {registry: parameter.registry}
		etcd:                parameter.etcd
		replicas:            parameter.replicas
		expose:              parameter.expose
		clusterFailover:     parameter.clusterFailover
		agentCertificateTTL: parameter.agentCertificateTTL
	}).output
}
