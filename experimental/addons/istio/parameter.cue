parameter: {
	// +usage=Istio version: an exact release, or a range within one minor, such as ~1.32.0, which moves Istio on whenever a newer patch is published (hence the exact default). Each minor runs as its own revision, named for it (1-32), and patches upgrade it in place. A new minor goes in beside the old one through canaryVersion, never in place: see the canary upgrades guide. From 1.31.0; 1.31 and 1.32 are the minors this addon knows
	// +ui:label=Istio Version
	// +ui:optionsFrom=chart:https://blob.istio.io/istio-release/charts/istiod
	// +ui:docs=https://kubevela.io/addons/catalog/istio/canary-upgrades
	version: *"1.32.1" | string
	// +usage=A second control plane at another minor, beside version's, for moving workloads across one at a time. Workloads opt in with the mesh trait's revision canary, or a namespace labelled istio.io/rev=canary, and move on their next restart. To finish, swap the two (version to this one, this one to the old version), restart what's left, then clear it. Clearing or changing it is refused while any pod still runs on its revision. Within two minors of version, and never the same minor
	// +ui:section=Upgrade
	// +ui:label=Canary Version
	// +ui:placeholder=1.32.1
	// +ui:optionsFrom=chart:https://blob.istio.io/istio-release/charts/istiod
	canaryVersion?: =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=How workloads join the mesh. ambient: a node proxy (ztunnel) and the CNI agent on every node carry pods' traffic, with waypoints for HTTP rules; pods need no sidecar, and sidecars still work where asked for. sidecar: an Envoy sidecar in each pod, and nothing on the nodes. A switch to sidecar is refused while anything is still enrolled in ambient
	// +ui:label=Data Plane
	// +ui:optionLabel=ambient:Ambient
	// +ui:optionLabel=sidecar:Sidecar
	dataPlane: *"ambient" | "sidecar"
	// +usage=Install the Istio CNI agent in sidecar mode too, so pods need no privileged init container. Required on OpenShift. Ambient always installs it
	// +ui:advanced
	// +ui:label=CNI Agent
	// +ui:showWhen=dataPlane == "sidecar"
	cni: *false | bool
	// +usage=The platform's own CNI layout, which the CNI agent needs on k3s, k3d, GKE, OpenShift, MicroK8s and minikube. Leave empty anywhere else. Every cluster the addon installs on takes the same value
	// +ui:advanced
	// +ui:label=Platform
	// +ui:optionLabel=:Other
	// +ui:optionLabel=k3s:k3s
	// +ui:optionLabel=k3d:k3d
	// +ui:optionLabel=gke:GKE
	// +ui:optionLabel=openshift:OpenShift
	// +ui:optionLabel=microk8s:MicroK8s
	// +ui:optionLabel=minikube:minikube
	platform: *"" | "k3s" | "k3d" | "gke" | "openshift" | "microk8s" | "minikube"
	// +usage=Namespace Istio runs in, and its root namespace, where mesh-wide policies go. Default: istio-system. Can't be changed once installed
	// +ui:advanced
	// +ui:label=Namespace
	// +ui:placeholder=istio-system
	namespace: *"istio-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Clusters to run Istio on. Leave empty for every cluster: each runs a mesh of its own
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Mutual TLS across the mesh. permissive: workloads in the mesh talk mTLS to each other and still take plaintext from anything outside it (Istio's default). strict: a mesh-wide PeerAuthentication refuses plaintext, so anything outside the mesh can no longer reach a workload in it
	// +ui:label=Mesh mTLS
	// +ui:optionLabel=permissive:Permissive
	// +ui:optionLabel=strict:Strict
	meshMTLS: *"permissive" | "strict"
	// +usage=Where workloads in the mesh may send traffic. ALLOW_ANY: anywhere. REGISTRY_ONLY: only to services Istio knows, in the cluster or added as service entries
	// +ui:advanced
	// +ui:label=Outbound Traffic
	// +ui:optionLabel=ALLOW_ANY:Anywhere
	// +ui:optionLabel=REGISTRY_ONLY:Only Known Services
	outboundTraffic: *"ALLOW_ANY" | "REGISTRY_ONLY"
	// +usage=Log every request each proxy handles to its standard output
	// +ui:advanced
	// +ui:label=Access Logs
	accessLogs: *false | bool
	// +usage=Have istiod analyse Istio's objects as they change and write what it finds to each one's status, as istioctl analyze would. The peer-authentication and authorization-policy definitions report its errors as their health
	// +ui:advanced
	// +ui:label=Analysis
	analysis: *true | bool
	// +usage=Replicas of istiod, the least its autoscaler keeps (it scales up to 5 on CPU). Ambient's status conditions aren't leader-elected, so Istio warns they may be unreliable with more than one
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=A PodDisruptionBudget for istiod, keeping one replica up through node drains. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Expose istiod's, the sidecars' and ztunnel's metrics to Prometheus, with a ServiceMonitor and PodMonitors. Needs the Prometheus operator's CRDs
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Keep Istio's CRDs when the addon is disabled, and with them every Istio policy, route and peer authentication in the cluster. false deletes the CRDs and all of those on disable
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool
	// +usage=CPU and memory for istiod. The chart asks for 500m and 2Gi, more than a small cluster has to spare
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=istiod Resources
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
	// +usage=CPU and memory for each sidecar and gateway proxy. Default: the chart's, 100m and 128Mi requested
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Proxy Resources
	proxyResources?: {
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
	// +usage=Run istiod only on nodes with these labels. The CNI agent and ztunnel run on every node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints istiod tolerates, so it can run on nodes kept for it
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
	// +usage=Kubernetes affinity rules for istiod, as in a pod spec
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
	// +usage=PriorityClass for istiod and the gateways Istio deploys. The CNI agent and ztunnel keep system-node-critical. Default: none
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry and path to pull Istio's images from instead of docker.io/istio, such as a mirror. Each image keeps its name under it, such as pilot or ztunnel
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com/istio
	imageRegistry?: string
	// +usage=Secrets in Istio's namespace holding the credentials to pull its images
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
