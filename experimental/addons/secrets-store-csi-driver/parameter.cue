parameter: {
	// +usage=Secrets Store CSI Driver chart version, exact, at 1.6.0 or later: the CRDs Job applies that release's CRDs. Upstream supports the newest minor and the one before
	// +ui:label=Driver Chart Version
	// +ui:placeholder=1.6.2
	// +ui:optionsFrom=chart:https://kubernetes-sigs.github.io/secrets-store-csi-driver/charts/secrets-store-csi-driver
	version: *"1.6.2" | string
	// +usage=Namespace the driver and its providers run in. Default: kube-system, as upstream, AKS and EKS install it. Its pods are privileged, so another namespace needs the privileged Pod Security level
	// +ui:advanced
	// +ui:label=Namespace
	// +ui:placeholder=kube-system
	namespace: *"kube-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster: a pod mounts secrets only where the driver runs
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=The providers to install beside the driver, one for each secret store your pods read from. The driver does nothing without one
	// +ui:section=Providers
	// +ui:label=Providers
	providers?: {
		// +usage=OpenBao's CSI provider, from OpenBao's own chart with the server and injector off
		// +ui:label=OpenBao
		openbao?: {
			// +usage=OpenBao's address. Default: the openbao addon's, in the openbao namespace
			// +ui:label=Address
			// +ui:placeholder=http://openbao.openbao.svc:8200
			address: *"http://openbao.openbao.svc:8200" | =~"^https?://"
			// +usage=OpenBao chart version, exact, at 0.30.0 or later
			// +ui:advanced
			// +ui:label=OpenBao Chart Version
			// +ui:placeholder=0.30.8
			// +ui:optionsFrom=chart:https://openbao.github.io/openbao-helm/openbao
			version: *"0.30.8" | string
		}
		// +usage=The Azure Key Vault provider, without the driver its chart bundles. Pods sign in with Microsoft Entra Workload ID or the node's managed identity, set on each volume
		// +ui:label=Azure Key Vault
		azure?: {
			// +usage=Azure provider chart version, exact, a 1.x at 1.8.0 or later
			// +ui:advanced
			// +ui:label=Azure Provider Chart Version
			// +ui:placeholder=1.8.2
			// +ui:optionsFrom=chart:https://azure.github.io/secrets-store-csi-driver-provider-azure/charts/csi-secrets-store-provider-azure
			version: *"1.8.2" | string
		}
		// +usage=The AWS Secrets Manager and Parameter Store provider, without the driver its chart bundles. Pods sign in with IAM roles for service accounts or EKS Pod Identity
		// +ui:label=AWS
		aws?: {
			// +usage=AWS region to read from, unless a volume names one. Leave empty for the node's, which the provider then reads from the node, so its chart grants it get on nodes and pods
			// +ui:label=Region
			// +ui:placeholder=eu-west-1
			region?: =~"^[a-z]{2}(-[a-z]+)+-[0-9]+$"
			// +usage=AWS provider chart version, exact, a 3.x
			// +ui:advanced
			// +ui:label=AWS Provider Chart Version
			// +ui:placeholder=3.2.0
			// +ui:optionsFrom=chart:https://aws.github.io/secrets-store-csi-driver-provider-aws/secrets-store-csi-driver-provider-aws
			version: *"3.2.0" | string
		}
	}
	// +usage=Let the driver write Kubernetes Secrets from the mounted objects, for the secrets field of volume and class. It may then read and write every Secret in the cluster. A synced Secret is there only while a pod mounts its class
	// +ui:label=Sync to Secrets
	syncSecret: *false | bool
	// +usage=Fetch mounted secrets again while pods run, so a changed value reaches them. Alpha upstream. A subPath mount never sees the change, and an app reading a value once at start needs a restart, which the reloader addon can do
	// +ui:label=Rotation
	rotation: *false | bool
	// +usage=Least time between fetches of a pod's secrets with rotation on. Default: 2m
	// +ui:advanced
	// +ui:label=Rotation Interval
	// +ui:type=Duration
	// +ui:placeholder=2m
	// +ui:showWhen=rotation
	rotationInterval: *"2m" | =~"^([0-9]+(\\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$"
	// +usage=Have Prometheus scrape the driver's metrics, with a PodMonitor. Needs the Prometheus operator's CRDs
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=The kubelet's root directory on the nodes. Default: /var/lib/kubelet. Change it only for a distribution that moves it, such as MicroK8s: with the wrong one, every mount fails
	// +ui:advanced
	// +ui:label=Kubelet Root Directory
	// +ui:placeholder=/var/lib/kubelet
	kubeletRootDir: *"/var/lib/kubelet" | =~"^/"
	// +usage=Where the CRD manifests are downloaded from: the driver's GitHub releases, or a mirror laid out the same way, v then the version, then the files
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://github.com/kubernetes-sigs/secrets-store-csi-driver/releases/download
	crdsURL: *"https://github.com/kubernetes-sigs/secrets-store-csi-driver/releases/download" | =~"^https?://"
	// +usage=CPU and memory for the driver container on each node. Default: the chart's, requests of 50m and 100Mi, limits of 200m and 200Mi. The sidecars and providers keep their charts' figures
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the driver and its providers only on nodes with these labels. A pod mounting secrets on any other node never starts
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the driver and its providers tolerate. Default: every taint, so they run on every node a pod might mount secrets on. Setting it replaces that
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
	// +usage=Kubernetes affinity rules for the driver and its providers, as in a pod spec. Setting it replaces the charts' own, which keep them off virtual nodes and Fargate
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
	// +usage=PriorityClass for the driver and its providers, such as system-node-critical
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull every image from instead of its own (registry.k8s.io for the driver, quay.io for OpenBao, mcr.microsoft.com for Azure, public.ecr.aws for AWS), such as a mirror. Images keep their paths under it, such as csi-secrets-store/driver
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in the install namespace holding the credentials to pull the images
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
