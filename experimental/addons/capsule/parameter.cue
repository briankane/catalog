parameter: {
	// +usage=Capsule chart version, exact or a range within one 0.x minor such as ~0.16.0, at 0.16.0 or later. A range upgrades Capsule whenever a newer chart in it is published, so the default is exact. The chart carries Capsule and capsule-proxy at the same version
	// +ui:label=Capsule Chart Version
	// +ui:placeholder=0.16.0
	// +ui:optionsFrom=chart:https://projectcapsule.github.io/charts/capsule
	version: *"0.16.0" | string
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster: Capsule's tenants are per cluster, and its namespace webhook covers its own cluster only
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Replicas of Capsule's controller and of its replications controller. Every namespace created or changed on the cluster waits on the controller's webhook, which refuses the change while no replica answers, so run 2 with highAvailability for anything real
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=A PodDisruptionBudget for each controller, so draining a node never takes every replica. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=What makes the webhooks' TLS certificate: capsule, Capsule itself, which needs nothing else, or cert-manager, which needs the cert-manager addon 3.0.0 or later
	// +ui:label=Certificates
	// +ui:optionLabel=capsule:Capsule
	// +ui:optionLabel=cert-manager:cert-manager
	certificates: *"capsule" | "cert-manager"
	// +usage=Who Capsule counts as its users: the users, groups and ServiceAccounts whose namespaces it puts in a tenant they own. KubeVela applying as the Application's author with --authentication-with-user passes only the groups its --authentication-group-pattern matches, kubevela:* by default, so widen the pattern to keep projectcapsule.dev, or list users by a kubevela: group, and let them read namespaces. See the guide's section on KubeVela and Capsule
	// +ui:label=Users
	// +ui:rowKey=name
	// +ui:itemLabel=name
	// +ui:docs=https://kubevela.io/addons/catalog/capsule/guide#kubevela-and-capsule
	users: *[{kind: "Group", name: "projectcapsule.dev"}] | [...{
		// +usage=User, Group or ServiceAccount
		// +ui:label=Kind
		kind: *"Group" | "User" | "ServiceAccount"
		// +usage=Name of the user, group or ServiceAccount, as Kubernetes authenticates it. Write a ServiceAccount as system:serviceaccount:namespace:name
		// +ui:label=Name
		name: =~"[^\\s]"
	}]
	// +usage=Capsule administrators: they may put a namespace into any tenant, and move one between tenants. Listing KubeVela's own ServiceAccount here lets every Application put a namespace into every tenant, whoever wrote it
	// +ui:label=Administrators
	// +ui:rowKey=name
	// +ui:itemLabel=name
	administrators?: [...{
		// +usage=User, Group or ServiceAccount
		// +ui:label=Kind
		kind: *"Group" | "User" | "ServiceAccount"
		// +usage=Name of the user, group or ServiceAccount, as Kubernetes authenticates it. Write a ServiceAccount as system:serviceaccount:namespace:name
		// +ui:label=Name
		name: =~"[^\\s]"
	}]
	// +usage=Make every namespace in a tenant start with the tenant's name and a dash, such as payments-dev. A tenant can override it
	// +ui:label=Force Tenant Prefix
	forceTenantPrefix: *false | bool
	// +usage=Namespaces matching this regular expression can't be put in a tenant, such as ^(kube|vela)-.*. Leave empty for none
	// +ui:label=Protected Namespaces
	// +ui:placeholder=^(kube|vela)-.*
	// +ui:advanced
	protectedNamespaceRegex: *"" | string
	// +usage=capsule-proxy, which lets a tenant owner list cluster-scoped objects through kubectl, such as their own namespaces. KubeVela and VelaUX don't use it
	// +ui:label=Capsule Proxy
	proxy: {
		// +usage=Install capsule-proxy
		// +ui:label=Enabled
		enabled: *false | bool
		// +usage=How the proxy's Service is exposed
		// +ui:label=Service Type
		// +ui:showWhen=enabled
		serviceType: *"ClusterIP" | "NodePort" | "LoadBalancer"
		// +usage=Host name for an Ingress in front of the proxy. The proxy serves TLS itself, so the ingress controller must pass TLS through or speak HTTPS to it. Leave empty for no Ingress
		// +ui:label=Ingress Host
		// +ui:placeholder=capsule.example.com
		// +ui:showWhen=enabled
		ingressHost?: string
		// +usage=IngressClass for that Ingress. Leave empty for the cluster's default
		// +ui:label=Ingress Class
		// +ui:showWhen=enabled
		ingressClassName?: string
	}
	// +usage=A ServiceMonitor for each controller's metrics, and the proxy's, for the Prometheus operator to scrape. Needs its ServiceMonitor CRD
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=CPU and memory for each of Capsule's controllers and the proxy. Default: the chart's, none set for the controllers
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=200m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=128Mi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=1
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=512Mi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run Capsule's controllers, its hook Jobs and the proxy only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints Capsule's controllers, its hook Jobs and the proxy tolerate, so they can run on nodes kept for them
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
	// +usage=Kubernetes affinity rules for Capsule's controllers, its hook Jobs and the proxy, as in a pod spec. The chart already prefers spreading each controller's replicas across nodes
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
	// +usage=PriorityClass for Capsule's controllers, its hook Jobs and the proxy, such as system-cluster-critical, so they are scheduled ahead of the workloads they check
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class Name
	priorityClassName?: string
	// +usage=Registry to pull Capsule's, the proxy's and the hook Jobs' images from instead of ghcr.io and docker.io, such as a mirror. Each image keeps its path under it, such as projectcapsule/capsule
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in capsule-system holding the credentials to pull Capsule's images
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
	// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=Install the Chart
	chartInstall: *true | bool
	// +usage=What installs the chart: vela (the built-in helmchart component, the default), flux (a HelmRelease; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Changing it on a running addon hands the release to the new installer in place: the one being left lets go first, so nothing is deleted or restarted
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=Install With
	installWith: *"vela" | "flux" | "argo"
	// +usage=Helm release to install or take over, if not the addon's own name. Upgrading from an addon that installed through the fluxcd addon, name its release after its namespace and the addon, joined by a hyphen, such as cert-manager-cert-manager for cert-manager in its default namespace. Refused on an addon that installs more than one chart, whose releases keep their charts' names
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=Release Name
	releaseName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$" & =~"^.{1,53}$"
	// +usage=Install the chart from a mirror of its repository
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=Chart Override
	chart?: {
		// +usage=Chart repository to install from instead of the chart's own, such as a mirror
		// +ui:label=Repository URL
		// +ui:placeholder=https://charts.example.com/mirror
		repoURL?: string
	}
	// +usage=Free-form override of the chart's values, applied over what the parameters above set. On an addon that installs more than one chart, keyed by chart name. Nothing checks them, so use it at your own risk
	// +ui:hidden
	// +ui:label=Overrides
	values?: {...}
	// --- end shared install parameters ---
}
