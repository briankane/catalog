import "strings"

cluster: {
	type:        "component"
	alias:       "RabbitMQ Cluster"
	description: "A RabbitMQ cluster on a series you choose, with every feature flag enabled, NetworkPolicies keeping its ports to its namespace and the namespaces it is shared with, and TLS from cert-manager or a Secret. It is protected from deletion until deletionProtection is turned off, as deleting it deletes its volumes and every message on them."
	attributes: {
		workload: {
			definition: {
				apiVersion: "rabbitmq.com/v1beta1"
				kind:       "RabbitmqCluster"
			}
			type: "rabbitmqclusters.rabbitmq.com"
		}
		status: {
			healthPolicy: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$l: *$o.metadata.labels | {}
				$gen: *$o.metadata.generation | 0
				$seen: *$s.observedGeneration | 0
				$true: [for c in *$s.conditions | [] if c.status == "True" {c.type}]
				$paused: (*$l["rabbitmq.com/pauseReconciliation"] | "") == "true"
				isHealth: !$paused && $seen >= $gen && len([for t in ["AllReplicasReady", "ClusterAvailable", "ReconcileSuccess"] if len([for x in $true if x == t {x}]) == 0 {t}]) == 0
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$l: *$o.metadata.labels | {}
				$gen: *$o.metadata.generation | 0
				$seen: *$s.observedGeneration | 0
				$conds: *$s.conditions | []
				$c: {for c in $conds {(c.type): c}}
				$want: *$o.spec.replicas | 1
				$ready: *$s.replicas | 0
				$reconcile: *$c.ReconcileSuccess | {}
				$why: [if $reconcile.reason != _|_ if $reconcile.reason == "UnsupportedOperation" {"scale down isn't supported: put replicas back to \($want) or more"}, if $reconcile.message != _|_ {$reconcile.message}, *$reconcile.reason | "the operator refused the spec"][0]
				message: [
					if (*$o.metadata.deletionTimestamp | "") != "" {"Deleting: the operator is removing the cluster and its volumes"},
					if (*$l["rabbitmq.com/pauseReconciliation"] | "") == "true" {"Paused: the operator leaves this cluster as it is (rabbitmq.com/pauseReconciliation)"},
					if $seen < $gen {"Waiting for the operator to take up the cluster's spec (generation \($gen))"},
					if (*$reconcile.status | "") == "False" {"The operator can't reconcile the cluster: \($why)"},
					if (*$c.AllReplicasReady.status | "") != "True" {"Waiting for replicas: \($ready)/\($want) ready"},
					if (*$c.ClusterAvailable.status | "") != "True" {"Waiting for the cluster's Service to have endpoints"},
					"\($ready)/\($want) replicas ready",
				][0]
				"""#
			details: #"""
				import "strings"

				$o: *context.output | {}
				$tls: *$o.spec.tls | {}
				$secure: (*$tls.secretName | "") != ""
				$only: *$tls.disableNonTLSListeners | false
				$image: *$o.spec.image | ""
				host: "\(*$o.metadata.name | "").\(*$o.metadata.namespace | "").svc"
				amqpPort: [if $secure && $only {5671}, 5672][0]
				managementPort: [if $secure && $only {15671}, 15672][0]
				tls: $secure
				adminSecret: "\(*$o.metadata.name | "")-default-user"
				$parts: strings.Split(strings.Split($image, "@")[0], "/")
				$last: $parts[len($parts)-1]
				version: [if $last =~ ":[0-9]+[.][0-9]+" {strings.Split(strings.Split($last, ":")[1], "-")[0]}, ""][0]
				"""#
		}
	}
}

template: {
	// Images pinned per series: an addon upgrade never moves a cluster's RabbitMQ.
	let Images = {
		"4.4": "rabbitmq:4.4.2-management"
		"4.3": "rabbitmq:4.3.9-management"
	}
	let R = [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/") + "/"}, ""][0]
	let TLS = [if parameter.tls != _|_ if parameter.tls.secret != _|_ {parameter.tls.secret}, if parameter.tls != _|_ if parameter.tls.issuer != _|_ {"\(context.name)-tls"}, ""][0]
	// A Secret cert-manager writes holds ca.crt beside the certificate, so it serves as the CA too.
	let CA = [if parameter.caSecret != _|_ {parameter.caSecret}, if parameter.tls != _|_ if parameter.tls.issuer != _|_ {TLS}, ""][0]
	let Stream = len([if parameter.plugins != _|_ for p in parameter.plugins if p == "rabbitmq_stream" {p}]) > 0
	let Shared = [if parameter.shareWith != _|_ for n in parameter.shareWith {n}]
	let Pods = {"app.kubernetes.io/name": context.name, "app.kubernetes.io/component": "rabbitmq"}
	let Namespaces = {
		names: [...string]
		out: [for n in names {
			if n == "*" {namespaceSelector: {}}
			if n != "*" {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": n}
		}]
	}

	output: {
		apiVersion: "rabbitmq.com/v1beta1"
		kind:       "RabbitmqCluster"
		metadata: {
			name: context.name
			labels: "rabbitmq.oam.dev/deletion-protection": "\(parameter.deletionProtection)"
			if len(Shared) > 0 {annotations: "rabbitmq.com/topology-allowed-namespaces": strings.Join(Shared, ",")}
		}
		spec: {
			image:    R + Images[parameter.version]
			replicas: parameter.replicas
			// The next minor's upgrade needs every feature flag of this one enabled.
			autoEnableAllFeatureFlags: true
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for n in parameter.imagePullSecrets {name: n}]}
			persistence: {
				storage: parameter.storage.size
				if parameter.storage.class != _|_ {storageClassName: parameter.storage.class}
			}
			if parameter.resources != _|_ {resources: parameter.resources}
			service: type: parameter.service.type
			if TLS != "" {
				tls: {
					secretName: TLS
					if CA != "" {caSecretName: CA}
					if parameter.requireTLS {disableNonTLSListeners: true}
				}
			}
			if parameter.plugins != _|_ || parameter.config != _|_ {
				rabbitmq: {
					if parameter.plugins != _|_ {additionalPlugins: parameter.plugins}
					if parameter.config != _|_ {additionalConfig: parameter.config}
				}
			}
			if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
			if parameter.affinity != _|_ {affinity: parameter.affinity}
		}
	}

	outputs: {
		if parameter.tls != _|_ if parameter.tls.issuer != _|_ {
			certificate: {
				apiVersion: "cert-manager.io/v1"
				kind:       "Certificate"
				metadata: name: TLS
				spec: {
					secretName: TLS
					issuerRef: {name: parameter.tls.issuer.name, kind: parameter.tls.issuer.kind, group: "cert-manager.io"}
					dnsNames: [
						context.name,
						"\(context.name).\(context.namespace)",
						"\(context.name).\(context.namespace).svc",
						"*.\(context.name)-nodes.\(context.namespace).svc",
						"*.\(context.name)-nodes.\(context.namespace).svc.cluster.local",
					]
				}
			}
		}
		if parameter.isolation.enabled {
			"network-policy": {
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: name: "\(context.name)-rabbitmq"
				spec: {
					podSelector: matchLabels: Pods
					policyTypes: ["Ingress"]
					ingress: [{
						// Clustering: epmd, inter-node traffic and the CLI tools, between the cluster's own pods.
						ports: [{port: 4369, protocol: "TCP"}, {port: 25672, protocol: "TCP"}, {port: 35672, endPort: 35682, protocol: "TCP"}]
						from: [{podSelector: matchLabels: Pods}]
					}, {
						// Clients, from the namespace and the namespaces it is shared with.
						ports: [
							{port: 5672, protocol: "TCP"},
							{port: 5671, protocol: "TCP"},
							if Stream {{port: 5552, protocol: "TCP"}},
							if Stream {{port: 5551, protocol: "TCP"}},
						]
						from: [{podSelector: {}}, for p in (Namespaces & {names: Shared}).out {p}]
					}, {
						// The HTTP API, which the topology operator manages vhosts, queues and users through.
						ports: [{port: 15672, protocol: "TCP"}, {port: 15671, protocol: "TCP"}]
						from: [{podSelector: {}}, for p in (Namespaces & {names: [parameter.isolation.operatorNamespace]}).out {p}]
					}, if parameter.monitoring {
						ports: [{port: 15692, protocol: "TCP"}]
						from: (Namespaces & {names: [parameter.isolation.monitoringNamespace]}).out
					}]
				}
			}
		}
		if parameter.monitoring {
			servicemonitor: {
				apiVersion: "monitoring.coreos.com/v1"
				kind:       "ServiceMonitor"
				metadata: name: "\(context.name)-rabbitmq"
				spec: {
					selector: matchLabels: "app.kubernetes.io/name": context.name
					endpoints: [{port: "prometheus"}]
				}
			}
		}
	}

	errs: [
		if parameter.replicas > 0 if mod(parameter.replicas, 2) == 0 if !parameter.allowEvenReplicas {"replicas is \(parameter.replicas): quorum queues need a majority, so an even count tolerates no more lost nodes than one fewer. Use \(parameter.replicas+1), or set allowEvenReplicas"},
		if parameter.tls != _|_ if parameter.tls.issuer != _|_ if parameter.tls.secret != _|_ {"tls takes an issuer or a secret, not both"},
		if parameter.tls != _|_ if parameter.tls.issuer == _|_ if parameter.tls.secret == _|_ {"tls takes an issuer to make the cluster's certificate, or the Secret holding it"},
		if parameter.requireTLS && TLS == "" {"requireTLS needs tls: an issuer to make the cluster's certificate, or the Secret holding it"},
		if parameter.caSecret != _|_ && TLS == "" {"caSecret needs tls: RabbitMQ verifies clients' certificates only on its TLS listeners"},
		for n in Shared if n == context.namespace {"shareWith lists \(n), the cluster's own namespace, which needs no sharing"},
		for n in Shared if n == "*" if len(Shared) > 1 {"shareWith lists \"*\" beside other namespaces: \"*\" already means every namespace, so list it alone"},
	]

	parameter: {
		// +usage=RabbitMQ series the cluster runs. Required, so an addon upgrade never moves a cluster's RabbitMQ: change it here, one minor at a time. 4.3 loses community support on 2027-01-31
		// +ui:label=RabbitMQ Version
		// +ui:optionLabel=4.4:RabbitMQ 4.4 (4.4.2)
		// +ui:optionLabel=4.3:RabbitMQ 4.3 (4.3.9)
		version: "4.4" | "4.3"
		// +usage=Nodes in the cluster: 1, or 3 or more for quorum queues that survive losing a node. It only goes up, or to 0 and back: the operator refuses a scale down. Default: 1
		// +ui:label=Replicas
		replicas: *1 | int & >=0 & <=99
		// +usage=Allow an even replicas count, which tolerates no more lost nodes than one fewer
		// +ui:advanced
		// +ui:label=Allow Even Replicas
		allowEvenReplicas: *false | bool
		// +usage=Each node's volume, which holds its queues' messages
		// +ui:label=Storage
		storage: {
			// +usage=Volume size, which can't shrink. Default: 10Gi
			// +ui:label=Size
			// +ui:type=Memory
			size: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?(Ki|Mi|Gi|Ti|Pi|Ei|k|M|G|T|P|E)?$"
			// +usage=StorageClass of the volumes. Default: the cluster's default class
			// +ui:label=Storage Class
			class?: string
		}
		// +usage=CPU and memory for each node. Default: the operator's, 1 CPU and 2Gi requested, 2Gi limit
		// +ui:advanced
		// +ui:label=Resources
		resources?: {
			// +usage=Reserved for each node
			// +ui:label=Requests
			requests?: {
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string
				// +ui:label=Memory
				// +ui:type=Memory
				memory?: string
			}
			// +usage=The most each node may use
			// +ui:label=Limits
			limits?: {
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string
				// +ui:label=Memory
				// +ui:type=Memory
				memory?: string
			}
		}
		// +usage=TLS on the cluster's AMQP, stream and HTTP listeners: a certificate cert-manager issues, or a Secret holding one (tls.crt, tls.key)
		// +ui:label=TLS
		// +ui:oneOf
		tls?: {
			// +usage=The cert-manager issuer to make the certificate with, for the cluster's Service and its nodes
			// +ui:label=Issuer
			issuer?: {
				// +usage=Issuer name
				// +ui:label=Name
				name: string
				// +usage=ClusterIssuer, or an Issuer in the cluster's namespace. Default: ClusterIssuer
				// +ui:label=Kind
				kind: *"ClusterIssuer" | "Issuer"
			}
			// +usage=Name of a Secret in the cluster's namespace holding its certificate
			// +ui:label=Secret
			// +ui:type=SecretSelect
			secret?: string
		}
		// +usage=Name of a Secret holding ca.crt, the CA clients' certificates are checked against. Default: the issued certificate's own CA, with an issuer
		// +ui:advanced
		// +ui:label=CA Secret
		// +ui:type=SecretSelect
		caSecret?: string
		// +usage=Serve TLS only, closing the plain AMQP and HTTP listeners. Needs tls
		// +ui:label=Require TLS
		requireTLS: *false | bool
		// +usage=RabbitMQ plugins to enable beside the operator's (management, prometheus, peer discovery), such as rabbitmq_shovel, rabbitmq_stream or rabbitmq_mqtt
		// +ui:label=Plugins
		plugins?: [...=~"^\\w+$"]
		// +usage=Lines added to rabbitmq.conf, such as vm_memory_high_watermark.relative = 0.6
		// +ui:advanced
		// +ui:label=Config
		// +ui:type=TextArea
		config?: string
		// +usage=Namespaces whose topology components (vhosts, queues, users) may use this cluster, and whose pods may reach its AMQP ports, or "*" for every namespace
		// +ui:label=Share With
		shareWith?: [...=~"^([a-z0-9]([-a-z0-9]*[a-z0-9])?|[*])$"]
		// +usage=A NetworkPolicy keeping the cluster's AMQP ports to its namespace and shareWith, its HTTP API to its namespace and the topology operator, and clustering to its own pods. Needs a CNI that enforces NetworkPolicies
		// +ui:advanced
		// +ui:label=Isolation
		isolation: {
			// +usage=Render the NetworkPolicy. Default: on
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=The namespace the topology operator runs in. Default: rabbitmq-system
			// +ui:label=Operator Namespace
			operatorNamespace: *"rabbitmq-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The namespace Prometheus scrapes from, with monitoring. Default: monitoring
			// +ui:label=Monitoring Namespace
			monitoringNamespace: *"monitoring" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=Refuse deleting the cluster, which deletes its volumes and every message on them. To delete it, turn this off and apply that on its own first. Default: on
		// +ui:label=Deletion Protection
		deletionProtection: *true | bool
		// +usage=A ServiceMonitor for RabbitMQ's Prometheus endpoint, for the prometheus addon's Prometheus
		// +ui:advanced
		// +ui:label=Monitoring
		// +ui:requiresAddon=prometheus
		monitoring: *false | bool
		// +usage=The cluster's Service, which clients reach it through
		// +ui:advanced
		// +ui:label=Service
		service: {
			// +usage=ClusterIP, or LoadBalancer or NodePort to reach it from outside the cluster. Default: ClusterIP
			// +ui:label=Type
			type: *"ClusterIP" | "LoadBalancer" | "NodePort"
		}
		// +usage=Registry to pull RabbitMQ's image from in place of Docker Hub, such as a mirror's registry.example.com, holding rabbitmq
		// +ui:advanced
		// +ui:label=Image Registry
		// +ui:placeholder=registry.example.com
		imageRegistry?: =~"^[^/\\s]+(/[^/\\s]+)*/?$"
		// +usage=Names of Secrets in the cluster's namespace to pull the image with
		// +ui:advanced
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
		// +usage=Taints every RabbitMQ pod tolerates
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key; leave empty with operator Exists to tolerate every taint
			key?: string
			// +usage=Equal matches the taint's value; Exists matches any value
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			value?: string
			// +usage=Taint effect to tolerate; leave empty for every effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
		// +usage=Kubernetes affinity rules for every RabbitMQ pod, as in a pod spec, such as a pod anti-affinity spreading them over nodes
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Affinity
		affinity?: {
			// +usage=Nodes the pods may run on
			// +ui:label=Node Affinity
			nodeAffinity?: {
				// +usage=Node rules that must hold; a node matching any one term will do
				// +ui:label=Required
				requiredDuringSchedulingIgnoredDuringExecution?: {
					// +usage=Terms, any one of which a node must match
					// +ui:label=Node Selector Terms
					nodeSelectorTerms: [...{
						// +usage=Node labels that must match
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
						// +usage=Node fields that must match, such as metadata.name
						// +ui:label=Match Fields
						matchFields?: [...{
							// +usage=Node field to match, such as metadata.name
							key: string
							// +usage=How the field is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
					}]
				}
				// +usage=Node rules the scheduler tries to meet, each with a weight
				// +ui:label=Preferred
				preferredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Weight, from 1 to 100
					weight: int & >=1 & <=100
					// +usage=The node rule
					preference: {
						// +usage=Node labels that must match
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
						// +usage=Node fields that must match, such as metadata.name
						// +ui:label=Match Fields
						matchFields?: [...{
							// +usage=Node field to match, such as metadata.name
							key: string
							// +usage=How the field is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
					}
				}]
			}
			// +usage=Pods to run alongside
			// +ui:label=Pod Affinity
			podAffinity?: {
				// +usage=Rules that must hold to schedule a pod
				// +ui:label=Required
				requiredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}]
				// +usage=Rules the scheduler tries to meet, each with a weight
				// +ui:label=Preferred
				preferredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Weight, from 1 to 100
					weight: int & >=1 & <=100
					// +usage=The rule
					// +ui:label=Rule
					podAffinityTerm: {
						// +usage=Pods to place relative to
						// +ui:label=Label Selector
						labelSelector?: {
							// +usage=Labels the pods must have
							// +ui:label=Match Labels
							matchLabels?: [string]: string
							// +usage=Label rules the pods must meet
							// +ui:label=Match Expressions
							matchExpressions?: [...{
								// +usage=Label to match
								key: string
								// +usage=How the label is matched
								operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
								// +usage=Values for In and NotIn
								values?: [...string]
							}]
						}
						// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
						// +ui:label=Topology Key
						topologyKey: string
						// +usage=Namespaces of those pods; leave empty for this pod's own
						namespaces?: [...string]
					}
				}]
			}
			// +usage=Pods to keep away from, such as other replicas
			// +ui:label=Pod Anti-Affinity
			podAntiAffinity?: {
				// +usage=Rules that must hold to schedule a pod
				// +ui:label=Required
				requiredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}]
				// +usage=Rules the scheduler tries to meet, each with a weight
				// +ui:label=Preferred
				preferredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Weight, from 1 to 100
					weight: int & >=1 & <=100
					// +usage=The rule
					// +ui:label=Rule
					podAffinityTerm: {
						// +usage=Pods to place relative to
						// +ui:label=Label Selector
						labelSelector?: {
							// +usage=Labels the pods must have
							// +ui:label=Match Labels
							matchLabels?: [string]: string
							// +usage=Label rules the pods must meet
							// +ui:label=Match Expressions
							matchExpressions?: [...{
								// +usage=Label to match
								key: string
								// +usage=How the label is matched
								operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
								// +usage=Values for In and NotIn
								values?: [...string]
							}]
						}
						// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
						// +ui:label=Topology Key
						topologyKey: string
						// +usage=Namespaces of those pods; leave empty for this pod's own
						namespaces?: [...string]
					}
				}]
			}
		}
	}
}
