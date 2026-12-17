parameter: {
	// +usage=Version of the vela-workflow chart to install, exact: the CRDs Job applies one release's CRDs. The chart and the controller share their version, so this is the controller's too. 0.8.1 is the first chart that leaves KubeVela's own step definitions alone
	// +ui:label=Workflow Chart Version
	// +ui:optionsFrom=chart:https://kubevela.github.io/charts/vela-workflow
	version: *"0.8.1" | string
	// +usage=Clusters to run the controller on. Default: the hub alone, where VelaUX's pipelines run. Add local to keep the hub when you name spokes
	// +ui:label=Clusters
	// +ui:optionsFrom=clusters
	clusters?: [...string]
	// +usage=Controller replicas. It elects a leader, so a second is a standby
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=A PodDisruptionBudget keeping one controller up through node drains. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Scrape the controller's metrics with a Prometheus Operator ServiceMonitor. Needs the ServiceMonitor CRD
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=WorkflowRuns the controller reconciles at once
	// +ui:advanced
	// +ui:label=Concurrent Reconciles
	concurrentReconciles: *4 | int & >=1
	// +usage=Queries per second the controller may make to the Kubernetes API
	// +ui:advanced
	// +ui:label=Kubernetes API QPS
	kubeQPS: *500 | int & >=1
	// +usage=Requests the controller may burst to the Kubernetes API above kubeQPS
	// +ui:advanced
	// +ui:label=Kubernetes API Burst
	kubeBurst: *1000 | int & >=1
	// +usage=Longest wait, in seconds, between checks of a step that is waiting
	// +ui:advanced
	// +ui:section=Workflows
	// +ui:label=Wait Backoff
	maxWorkflowWaitBackoffTime: *60 | int & >=1
	// +usage=Longest wait, in seconds, before a failed step is tried again
	// +ui:advanced
	// +ui:section=Workflows
	// +ui:label=Failed Backoff
	maxWorkflowFailedBackoffTime: *300 | int & >=1
	// +usage=Times a step that errors is tried before the run fails
	// +ui:advanced
	// +ui:section=Workflows
	// +ui:label=Step Retries
	maxWorkflowStepErrorRetryTimes: *10 | int & >=0
	// +usage=Most items a forEach step may run over
	// +ui:advanced
	// +ui:section=Workflows
	// +ui:label=forEach Items
	forEachMaxItems: *50 | int & >=1
	// +usage=Suspend a run when a step fails, rather than failing the run, so it can be fixed and resumed
	// +ui:section=Workflows
	// +ui:label=Suspend on Failure
	suspendOnFailure: *false | bool
	// +usage=Let a WorkflowRun annotated workflowrun.oam.dev/cel-expressions: "true" use $( ) expressions in step properties, forEach items and if conditions
	// +ui:section=Workflows
	// +ui:label=CEL Expressions
	celExpressions: *false | bool
	// +usage=Outbound HTTP from request and webhook steps
	// +ui:section=HTTP
	// +ui:label=HTTP
	http: {
		// +usage=Allow outbound HTTP from steps at all
		// +ui:label=Enabled
		enabled: *true | bool
		// +usage=Refuse HTTP to in-cluster, RFC 1918 and ULA addresses, so a run can't reach services inside your network through a request step
		// +ui:label=Block Private Addresses
		blockPrivateAddresses: *false | bool
		// +usage=Longest timeout a step's request may set, as a Go duration such as 60s or 2m
		// +ui:label=Max Timeout
		// +ui:type=Duration
		maxTimeout: *"60s" | =~"^([0-9]+(\\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$"
		// +usage=Largest response body a step's request may read, in bytes
		// +ui:label=Max Response Bytes
		maxResponseBytes: *1048576 | int & >=1
	}
	// +usage=Wake a waiting run as soon as kube-trigger records an event on the EventListener named for it, rather than at its next backoff. Installs the kube-trigger addon, whose CRD the controller watches
	// +ui:advanced
	// +ui:label=Watch Event Listeners
	watchEventListeners: *false | bool
	// +usage=Set CUE_EXPERIMENT=evalv3=0,keepvalidators=0 on the controller, keeping CUE's older evaluator for step templates written for it
	// +ui:advanced
	// +ui:label=CUE Experiment Variable
	enableCueExpVariable: *true | bool
	// +usage=CPU and memory for the controller
	// +ui:section=Pods
	// +ui:label=Resources
	resources: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu: *"50m" | string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			memory: *"20Mi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu: *"500m" | string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			memory: *"1Gi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the controller, and the chart's hook Jobs, only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the controller and the hook Jobs tolerate, so they can run on nodes kept for them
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
	// +usage=Kubernetes affinity rules for the controller and the hook Jobs, as in a pod spec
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
	// +usage=PriorityClass for the controller. Default: none
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Pull policy of the controller's image
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Policy
	imagePullPolicy: *"IfNotPresent" | "Always" | "Never"
	// +usage=Registry to pull the controller and the hook Jobs' alpine/k8s image from, such as a mirror. Each image keeps its path under it, such as oamdev/vela-workflow, so the mirror needs both
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com/mirror
	imageRegistry?: =~"^[^\\s]+$"
	// +usage=Secrets in vela-system holding the registry's credentials, by name
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// +usage=Where the CRDs Job downloads the chart's CRDs from, such as a mirror of github.com/kubevela/workflow: it reads the files under v0.8.1/charts/vela-workflow/crds/ there, for version 0.8.1
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=CRDs URL
	crdsURL: *"https://raw.githubusercontent.com/kubevela/workflow" | string
	// +usage=Controller image repository, kept from the 0.7 addon for a mirror. Prefer imageRegistry
	// +ui:hidden
	image?: string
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
	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: vela-workflow
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations and guards, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
		// +usage=Stamps Helm's ownership on what 0.7 applied that the chart renders under the same names, the controller's Deployment, ServiceAccount and RBAC, so the chart upgrades the running controller in place. The CRD is the CRDs Job's and isn't stamped. It runs unless switched off here
		// +ui:label=Take Over 0.x
		"takeover-0x": *true | bool
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
