parameter: {
	// +usage=Loki chart version, from grafana-community/helm-charts: exact, or a range within one major, at 22.0.0 or later. A range upgrades Loki whenever a newer chart in it is published, hence the exact default. Loki's index and write-ahead log only move forward, so never lower it
	// +ui:label=Loki Chart Version
	// +ui:placeholder=22.0.1
	// +ui:optionsFrom=chart:https://grafana-community.github.io/helm-charts/loki
	version: *"22.0.1" | string
	// +usage=Namespace Loki runs in. It answers at http://loki.NAMESPACE:3100 (http://loki.o11y-system:3100 by default), which the file-logs trait and the vector and grafana addons' docs assume is o11y-system
	// +ui:label=Namespace
	// +ui:placeholder=o11y-system
	namespace: *"o11y-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Deploy Loki to the named clusters. Default: the hub alone, one Loki for the platform, which every cluster's log agent sends to. Before 1.0.0 this placed the bundled log agents, and Loki was always on the hub
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Size of Loki's volume, such as 10Gi: its logs on the filesystem, or with objectStorage its write-ahead log and index cache. Default: 10Gi
	// +ui:label=Storage Size
	// +ui:placeholder=10Gi
	storage: *"10Gi" | =~"^([1-9][0-9]{0,63})(E|P|T|G|M|K|Ei|Pi|Ti|Gi|Mi|Ki)$"
	// +usage=StorageClass for Loki's volume. Default: the cluster's default class
	// +ui:label=Storage Class
	storageClassName?: string
	// +usage=Keep the logs in an S3-compatible bucket, such as one from the seaweedfs addon, MinIO or AWS S3, instead of on Loki's volume. Needed for more than one replica
	// +ui:label=Object Storage
	objectStorage?: {
		// +usage=The store's S3 address, such as http://shared-s3.storage:8333 for the seaweedfs addon. Leave it out for AWS S3
		// +ui:label=Endpoint
		// +ui:placeholder=http://shared-s3.storage:8333
		endpoint?: =~"^https?://[^/\\s]+$"
		// +usage=The bucket Loki writes its chunks and index to
		// +ui:label=Bucket
		// +ui:placeholder=logs
		bucket: =~"^[a-z0-9][-.a-z0-9]{1,61}[a-z0-9]$"
		// +usage=The bucket's region. Default: us-east-1 with an endpoint
		// +ui:label=Region
		// +ui:placeholder=us-east-1
		region?: =~"^[a-z0-9-]+$"
		// +usage=Address the bucket in the path (endpoint/bucket) rather than as a host name, as most stores outside AWS need. Default: on with an endpoint, off without
		// +ui:advanced
		// +ui:label=Path Style
		pathStyle?: bool
		// +usage=Reach the endpoint over plain HTTP, or HTTPS without checking its certificate
		// +ui:advanced
		// +ui:label=Insecure
		insecure: *false | bool
		// +usage=A Secret in Loki's namespace holding the access key, such as the one a seaweedfs bucket writes. Leave it out to use the pod's own cloud identity, such as IAM roles for service accounts on EKS
		// +ui:label=Credentials Secret
		secretRef?: {
			// +usage=The Secret's name
			// +ui:label=Name
			// +ui:placeholder=logs-s3
			name: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
			// +usage=Key holding the access key ID. Default: accessKey, as the seaweedfs addon writes it
			// +ui:label=Access Key ID Key
			accessKeyIdKey: *"accessKey" | =~"^[-._a-zA-Z0-9]+$"
			// +usage=Key holding the secret access key. Default: secretKey, as the seaweedfs addon writes it
			// +ui:label=Secret Access Key Key
			secretAccessKeyKey: *"secretKey" | =~"^[-._a-zA-Z0-9]+$"
		}
	}
	// +usage=How many Loki pods. More than one needs objectStorage; at three or more each write goes to three of them, so one can go without losing anything. Each runs on a node of its own. Default: 1
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=How long Loki keeps logs
	// +ui:label=Retention
	retention: {
		// +usage=How long Loki keeps a log line, such as 744h (31 days), 30d or 2w. Default: 744h
		// +ui:label=Period
		// +ui:placeholder=744h
		period: *"744h" | =~"^[0-9]+(h|d|w|y)$"
		// +usage=Namespaces kept for longer or shorter than period, picked by the label the log agent puts on each stream
		// +ui:label=Namespaces
		// +ui:rowKey=namespace
		// +ui:itemLabel=namespace
		namespaces?: [...{
			// +usage=The namespace
			// +ui:label=Namespace
			// +ui:placeholder=team-a
			namespace: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=How long its logs are kept, such as 7d
			// +ui:label=Period
			// +ui:placeholder=7d
			period: =~"^[0-9]+(h|d|w|y)$"
		}]
		// +usage=The stream label holding a log line's namespace. Default: vector_namespace, the one the vector addon's Loki sink sets
		// +ui:advanced
		// +ui:label=Namespace Label
		// +ui:placeholder=vector_namespace
		namespaceLabel: *"vector_namespace" | =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
		// +usage=More retention periods, each for the streams a LogQL selector matches. Where several match, the highest priority wins; namespaces above have priority 1
		// +ui:advanced
		// +ui:label=Streams
		// +ui:rowKey=selector
		// +ui:itemLabel=selector
		streams?: [...{
			// +usage=A LogQL stream selector, such as {app="audit"}
			// +ui:label=Selector
			// +ui:placeholder={app="audit"}
			selector: =~"^\\{.+\\}$"
			// +usage=How long these streams are kept, such as 90d
			// +ui:label=Period
			// +ui:placeholder=90d
			period: =~"^[0-9]+(h|d|w|y)$"
			// +usage=Which wins where several selectors match a stream: the highest. Default: 2
			// +ui:label=Priority
			priority: *2 | int & >=1
		}]
	}
	// +usage=Load LogQL alert rules from loki/v1alpha1/alert-rules components in any namespace, and install that definition. Loki reads only ConfigMaps for them, never Secrets
	// +ui:label=Alert Rules
	rules: *true | bool
	// +usage=The Alertmanager Loki's alerts go to. Default: the prometheus addon's
	// +ui:label=Alertmanager URL
	// +ui:placeholder=http://prometheus-alertmanager.monitoring:9093
	// +ui:showWhen=rules
	alertmanagerURL: *"http://prometheus-alertmanager.monitoring:9093" | =~"^https?://[^\\s]+$"
	// +usage=A Loki data source for the grafana addon, as a ConfigMap its sidecar loads from any namespace. Harmless without Grafana
	// +ui:label=Grafana Data Source
	grafanaDatasource: *true | bool
	// +usage=Keep the cluster's Kubernetes events in Loki, pushed by a small Grafana Alloy beside it with no log agent needed. Query them with {job="kubernetes-events"}
	// +ui:label=Kubernetes Events
	events: *true | bool
	// +usage=How Loki's Service is reached: ClusterIP, in the cluster alone, or NodePort or LoadBalancer for log agents on other clusters. It answers on port 3100 either way, with no authentication, so keep it off networks you don't trust
	// +ui:label=Service Type
	serviceType: *"ClusterIP" | "NodePort" | "LoadBalancer" | ""
	// +usage=Memcached caches for chunks and query results. Worth it with objectStorage; they need a few GiB of memory, which a small cluster may not have
	// +ui:advanced
	// +ui:label=Caches
	caches: *false | bool
	// +usage=A ServiceMonitor, alert and recording rules for Loki's own metrics, and its dashboards for the grafana addon. Needs the prometheus addon, or the Prometheus operator's CRDs
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=CPU and memory for Loki. Default: none set
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=256Mi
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
			// +ui:placeholder=1Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run Loki only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints Loki tolerates, so it can run on nodes kept for it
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
	// +usage=Kubernetes affinity rules for Loki, as in a pod spec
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
	// +usage=PriorityClass for Loki
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=When to pull Loki's images
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Policy
	imagePullPolicy: *"IfNotPresent" | "Never" | "Always"
	// +usage=Registry to pull Loki's images from instead of docker.io, such as a mirror. Each image keeps its path under it, such as grafana/loki
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in Loki's namespace holding the credentials to pull the images
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]

	// Parameters of loki 0.3, still read from an install that set them.

	// +usage=From loki 0.3: true installed the log agents without Loki. Use chartInstall; the agents are the vector addon's now
	// +ui:hidden
	agentOnly?: bool
	// +usage=From loki 0.3, ignored: version picks Loki, imageRegistry a mirror
	// +ui:hidden
	image?: string
	// +usage=From loki 0.3, ignored: logs are collected by the vector addon, with a loki sink
	// +ui:hidden
	agent?: string
	// +usage=From loki 0.3, ignored: logs are collected by the vector addon
	// +ui:hidden
	promtailImage?: string
	// +usage=From loki 0.3, ignored: logs are collected by the vector addon
	// +ui:hidden
	vectorImage?: string
	// +usage=From loki 0.3, ignored: logs are collected by the vector addon
	// +ui:hidden
	vectorControllerImage?: string
	// +usage=From loki 0.3, ignored: the vector addon's platformLogs and logs trait pick what's collected
	// +ui:hidden
	stdout?: string
	// +usage=From loki 0.3, ignored: only the bundled agents read it. Give the vector addon's loki sink the endpoint
	// +ui:hidden
	lokiURL?: string

	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
// +ui:advanced
// +ui:section=Install
// +ui:label=Install the Chart
chartInstall: *true | bool
// +usage=What installs the chart: vela (the built-in helmchart component, the default), flux (a HelmRelease; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Changing it on a running addon reinstalls the chart, keeping its CRDs and custom resources; argo to vela is refused, as Helm won't take over what Argo CD applied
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
	// loki 0.3's agentOnly, stored by an install that set it.
	if agentOnly != _|_ {chartInstall: !agentOnly}

	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: loki
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
		// +usage=Deletes 0.3.2's Loki (its Deployment, Service and ConfigMap loki), whose names the chart takes, so the chart installs. The logs 0.3.2 kept aren't carried over, and none are collected until the chart's Loki starts. It runs unless switched off here
		// +ui:label=Clear 0.x
		"clear-0x": *true | bool
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
