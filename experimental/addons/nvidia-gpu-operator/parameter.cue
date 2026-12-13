parameter: {
	// +usage=GPU Operator chart version, exact, at v26.3.0 or later, with its leading v as NVIDIA publishes it: the chart's, and the release whose CRDs the addon applies. A range is refused on every installer, since the CRDs come from one release. The addon knows the CRDs of the 26.3 and 26.7 lines; NVIDIA supports upgrades within a line or to the next one
	// +ui:label=GPU Operator Chart Version
	// +ui:placeholder=v26.7.3
	// +ui:optionsFrom=chart:https://helm.ngc.nvidia.com/nvidia/gpu-operator
	version: *"v26.7.3" | string
	// +usage=Where the CRDs Job downloads the operator's CRDs, as this URL, then the version's tag, then /deployments/gpu-operator/crds/ and each file. Default: NVIDIA's gpu-operator repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/NVIDIA/gpu-operator
	crdsURL: *"https://raw.githubusercontent.com/NVIDIA/gpu-operator" | =~"^https?://"
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster, each with an operator of its own. A cluster with no GPU nodes runs the operator and node feature discovery, and nothing on its nodes beyond that
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=How pods get GPUs: device-plugin, whole GPUs (or time-sliced or MIG shares) asked for as nvidia.com/gpu in a container's limits, through the ClusterPolicy; or dra, Dynamic Resource Allocation, GPUs claimed through ResourceClaims of the gpu.nvidia.com device class, through a GPUCluster. The two can't run in one cluster. dra needs chart v26.7.0 or later, Kubernetes 1.34.2 or later, and installWith flux or argo (KubeVela's own installer checks the chart in a dry run that can't see the DRA API), and is experimental upstream
	// +ui:label=Allocation
	// +ui:optionLabel=device-plugin:Device plugin (nvidia.com/gpu)
	// +ui:optionLabel=dra:Dynamic Resource Allocation
	allocation: *"device-plugin" | "dra"
	// +usage=Where the NVIDIA driver comes from: operator, a driver container the operator runs on every GPU node; pools, the same through NVIDIADriver resources, so node pools can run different drivers (add them with the driver component); preinstalled, the driver already on the nodes, as on EKS's NVIDIA AMIs, GKE and AKS GPU node pools and DGX OS
	// +ui:label=Driver
	// +ui:optionLabel=operator:Run by the operator
	// +ui:optionLabel=pools:Per node pool (NVIDIADriver)
	// +ui:optionLabel=preinstalled:Already on the nodes
	driver: *"operator" | "pools" | "preinstalled"
	// +usage=NVIDIA driver version the operator installs, such as 580.95.05. Default: the chart's
	// +ui:label=Driver Version
	// +ui:placeholder=595.91.07
	// +ui:showWhen=driver != "preinstalled"
	driverVersion?: =~"^[0-9]+(\\.[0-9]+){0,2}$"
	// +usage=Install the NVIDIA Container Toolkit on each GPU node. Set false where the node image carries it already
	// +ui:label=Container Toolkit
	toolkit: *true | bool
	// +usage=The nodes' container runtime: auto, containerd or CRI-O where they keep their usual paths; k3s, containerd as K3s and RKE2 run it, whose socket is at /run/k3s/containerd/containerd.sock
	// +ui:advanced
	// +ui:label=Container Runtime
	// +ui:optionLabel=auto:Detected
	// +ui:optionLabel=k3s:K3s or RKE2
	containerRuntime: *"auto" | "k3s"
	// +usage=Run NVIDIA's device plugin on GPU nodes. Set false where another plugin registers the GPUs on every GPU node, such as HAMi's or KAITO's. To leave it off a few nodes only, label them nvidia.com/gpu.deploy.device-plugin=false
	// +ui:label=Device Plugin
	// +ui:showWhen=allocation == "device-plugin"
	devicePlugin: *true | bool
	// +usage=Share each GPU between pods: none, a whole GPU per nvidia.com/gpu; time-slicing, pods take turns on it, with no memory or fault isolation; mps, CUDA's Multi-Process Service, which splits its memory and compute evenly between them. Either way each GPU is advertised as sharedReplicas nvidia.com/gpu
	// +ui:label=GPU Sharing
	// +ui:optionLabel=none:None
	// +ui:optionLabel=time-slicing:Time-slicing
	// +ui:optionLabel=mps:MPS
	// +ui:showWhen=allocation == "device-plugin"
	sharing: *"none" | "time-slicing" | "mps"
	// +usage=How many nvidia.com/gpu each GPU is advertised as when shared, 2 or more. Default: 4
	// +ui:label=Shared Replicas
	// +ui:showWhen=sharing != "none"
	sharedReplicas: *4 | int & >=2
	// +usage=How MIG partitions are advertised: single, every partition as nvidia.com/gpu (each node partitioned one way); mixed, each profile as its own resource, such as nvidia.com/mig-1g.10gb. The partitions themselves are a node label, nvidia.com/mig.config
	// +ui:advanced
	// +ui:label=MIG Strategy
	// +ui:optionLabel=single:Single
	// +ui:optionLabel=mixed:Mixed
	migStrategy: *"single" | "mixed"
	// +usage=Run Node Feature Discovery, which finds the GPU nodes for the operator. Set false where it already runs, such as beside KAITO with gpuFeatureDiscovery on, or OpenShift's NFD operator: two of them fight over the same labels and CRDs
	// +ui:advanced
	// +ui:label=Node Feature Discovery
	nodeFeatureDiscovery: *true | bool
	// +usage=ServiceMonitors for the GPU metrics DCGM exporter serves from each GPU node, and for the operator's own, so Prometheus scrapes them. Needs the ServiceMonitor CRD, such as from the prometheus addon
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=NVIDIA's DCGM exporter dashboard, as a ConfigMap labelled grafana_dashboard that the grafana addon loads, in the NVIDIA folder. It reads DCGM exporter's metrics from Prometheus, so it wants monitoring on too
	// +ui:label=Dashboards
	// +ui:requiresAddon=grafana
	dashboards: *false | bool
	// +usage=Taints the operator's pods on GPU nodes (the driver, toolkit, device plugin, DCGM exporter and the rest) tolerate. Default: nvidia.com/gpu with any value and effect NoSchedule, the taint GPU node pools usually carry
	// +ui:advanced
	// +ui:section=GPU Nodes
	// +ui:label=GPU Node Tolerations
	gpuNodeTolerations?: [...{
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
	// +usage=CPU and memory for the operator. Default: the chart's, requests of 200m and 100Mi, limits of 500m and 350Mi. A value set here replaces the chart's for that key alone
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=500m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=2Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=2
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=4Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the operator only on nodes with these labels. Default: Linux nodes. Its pods on GPU nodes go wherever the GPUs are
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the operator tolerates, so it can run on nodes kept for it. Default: the control plane's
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
	// +usage=Kubernetes affinity rules for the operator, as in a pod spec. Default: the control plane preferred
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
	// +usage=PriorityClass for the operator. Default: system-node-critical
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull every image from instead of nvcr.io and registry.k8s.io, such as a mirror. Each image keeps its path under it, such as nvidia/gpu-operator or nfd/node-feature-discovery
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: =~"^[a-z0-9]([-a-z0-9.:]*[a-z0-9])?(/[a-z0-9]([-a-z0-9._]*[a-z0-9])?)*/?$"
	// +usage=Secrets in the gpu-operator namespace holding the credentials to pull the images, for the operator and every pod it runs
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
