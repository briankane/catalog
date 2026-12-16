parameter: {
	// +usage=kube-prometheus-stack chart version, exact, at 88.0.0 or later: the chart's, and the release whose CRDs the addon applies. A range is refused on every installer, since the CRDs come from one release. The chart moves major most weeks, for its CRDs and subcharts, which an upgrade applies
	// +ui:label=Chart Version
	// +ui:placeholder=96.0.0
	// +ui:optionsFrom=chart:https://prometheus-community.github.io/helm-charts/kube-prometheus-stack
	version: *"96.0.0" | string
	// +usage=Where the CRDs Job downloads the Prometheus operator's CRDs, as this URL, then /kube-prometheus-stack- and the version, then /charts/kube-prometheus-stack/charts/crds/crds/ and each file. Default: the prometheus-community helm-charts repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/prometheus-community/helm-charts
	crdsURL: *"https://raw.githubusercontent.com/prometheus-community/helm-charts" | =~"^https?://"
	// +usage=Namespace Prometheus, Alertmanager and the operator run in. Default: monitoring
	// +ui:label=Namespace
	// +ui:placeholder=monitoring
	namespace: *"monitoring" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster, each with a Prometheus of its own
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=How long Prometheus keeps samples, as a number and a unit: ms, s, m, h, d, w or y. Default: 10d
	// +ui:label=Retention
	// +ui:placeholder=10d
	retention: *"10d" | =~"^[0-9]+(ms|s|m|h|d|w|y)$"
	// +usage=The most disk Prometheus keeps samples in, oldest dropped first, as a number and a unit: B, KB, MB, GB, TB, PB or EB. Leave empty for no limit beyond retention
	// +ui:advanced
	// +ui:label=Retention Size
	// +ui:placeholder=45GB
	retentionSize?: =~"^[0-9]+(\\.[0-9]+)?(B|KB|MB|GB|TB|PB|EB)$"
	// +usage=A volume per Prometheus replica to keep samples in. Leave it out and Prometheus keeps them in an emptyDir, which a restart empties
	// +ui:label=Storage
	storage?: {
		// +usage=Size of each replica's volume, set when the volume is made
		// +ui:label=Size
		// +ui:type=Memory
		// +ui:placeholder=50Gi
		size: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass for the volumes. Default: the cluster's default class
		// +ui:label=Storage Class
		storageClassName?: string
	}
	// +usage=Prometheus replicas. Each scrapes every target on its own, so two or more keep metrics flowing while one restarts
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=A PodDisruptionBudget for Prometheus and the operator, and two Alertmanager replicas with one of their own, so draining a node never takes them all. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Run Alertmanager, which routes the alerts Prometheus fires to the receivers AlertmanagerConfigs name
	// +ui:label=Alertmanager
	alertmanager: *true | bool
	// +usage=Run the chart's Grafana, with its Kubernetes dashboards and Prometheus as its data source. Default: off
	// +ui:label=Grafana
	grafana: *false | bool
	// +usage=Run node-exporter on every node, for node CPU, memory, disk and network metrics. It listens on port 9100 of each node's own network
	// +ui:advanced
	// +ui:label=Node Exporter
	nodeExporter: *true | bool
	// +usage=Run kube-state-metrics, for metrics on the state of Deployments, Pods, Nodes and the rest of the cluster's objects
	// +ui:advanced
	// +ui:label=Kube State Metrics
	kubeStateMetrics: *true | bool
	// +usage=Scrape etcd, the scheduler, the controller manager and kube-proxy, with their rules and alerts. Turn it off where the provider runs the control plane out of reach (EKS, GKE, AKS) or k3s folds it into one process, or their down alerts fire for good
	// +ui:label=Control Plane
	controlPlane: *true | bool
	// +usage=The chart's recording rules and alerts for Kubernetes, nodes and Prometheus itself
	// +ui:advanced
	// +ui:label=Default Rules
	defaultRules: *true | bool
	// +usage=Labels every ServiceMonitor, PodMonitor, Probe, ScrapeConfig and PrometheusRule must carry to be picked up. Leave empty to pick up all of them, in every namespace, as other addons' monitoring parameters expect
	// +ui:advanced
	// +ui:label=Monitor Labels
	monitorLabels?: [string]: string
	// +usage=Thanos for this Prometheus, with the thanos addon on the hub. Either a sidecar, which serves this Prometheus's data to Thanos Query and, with objectStorage, uploads each two-hour block to a bucket, or receive, which sends every sample to a Thanos Receive by remote write. Every Prometheus carries its cluster's name as the cluster label either way, which Thanos needs to tell the clusters apart
	// +ui:label=Thanos
	thanos?: {
		// +usage=Upload each two-hour block to a bucket, for the thanos addon's Store Gateway to serve as history. Every cluster writing to the bucket needs the Secret in its own namespace. Leave it out for the sidecar alone, which Query reads live where it can reach it
		// +ui:label=Object Storage
		// +ui:oneOf
		objectStorage?: close({
			// +usage=An S3 or S3-compatible bucket, such as one from the seaweedfs addon, MinIO or AWS S3
			// +ui:label=S3 or S3-compatible
			s3: {
				// +usage=The store's S3 address, such as http://shared-s3.storage:8333 for the seaweedfs addon. Leave it out for AWS S3
				// +ui:label=Endpoint
				// +ui:placeholder=http://shared-s3.storage:8333
				endpoint?: =~"^https?://[^/\\s]+$"
				// +usage=The bucket the blocks go to
				// +ui:label=Bucket
				// +ui:placeholder=metrics
				bucket: =~"^[a-z0-9][-.a-z0-9]{1,61}[a-z0-9]$"
				// +usage=The bucket's region. Default: us-east-1 with an endpoint
				// +ui:label=Region
				// +ui:placeholder=us-east-1
				region?: =~"^[a-z0-9-]+$"
				// +usage=Address the bucket in the path (endpoint/bucket) rather than as a host name, as most stores outside AWS need. Default: on with an endpoint, off without
				// +ui:advanced
				// +ui:label=Path Style
				pathStyle?: bool
				// +usage=Reach an https endpoint without checking its certificate. An http endpoint is plain HTTP whatever this says
				// +ui:advanced
				// +ui:label=Insecure
				insecure: *false | bool
				// +usage=A Secret in this namespace holding the access key, such as the one a seaweedfs bucket writes. Leave it out to use the pod's own cloud identity, such as IAM roles for service accounts on EKS
				// +ui:label=Credentials Secret
				secretRef?: {
					// +usage=The Secret's name
					// +ui:label=Name
					// +ui:placeholder=metrics-s3
					name: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
					// +usage=Key holding the access key ID. Default: accessKey, as the seaweedfs addon writes it
					// +ui:label=Access Key ID Key
					accessKeyIdKey: *"accessKey" | =~"^[-._a-zA-Z0-9]+$"
					// +usage=Key holding the secret access key. Default: secretKey, as the seaweedfs addon writes it
					// +ui:label=Secret Access Key Key
					secretAccessKeyKey: *"secretKey" | =~"^[-._a-zA-Z0-9]+$"
				}
			}
		}) | close({
			// +usage=A Secret in this namespace holding a whole Thanos objstore config, for GCS, Azure, Swift or any other store Thanos reads
			// +ui:label=Thanos objstore Secret
			secret: {
				// +usage=The Secret's name
				// +ui:label=Name
				// +ui:placeholder=thanos-objstore
				name: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
				// +usage=Key holding the config. Default: objstore.yml
				// +ui:label=Key
				key: *"objstore.yml" | =~"^[-._a-zA-Z0-9]+$"
			}
		})
		// +usage=Send every sample to a Thanos Receive by remote write, in place of the sidecar. Receive uploads the blocks, so leave objectStorage out
		// +ui:label=Receive
		receive?: {
			// +usage=Receive's remote-write URL, the same from every cluster, the hub included, such as https://thanos-receive.example.com:10908/api/v1/receive
			// +ui:label=URL
			// +ui:placeholder=https://thanos-receive.example.com:10908/api/v1/receive
			url: =~"^https?://[^\\s]+$"
			// +usage=Sign in to Receive with a client certificate, from a kubernetes.io/tls Secret in this namespace on each cluster that also holds ca.crt, the CA Receive's certificate is checked against, as cert-manager writes them. Leave it out only for a Receive in the same cluster
			// +ui:label=TLS
			tls?: {
				// +usage=The Secret's name
				// +ui:label=Secret
				// +ui:placeholder=thanos-receive-client
				secret: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
				// +usage=The name on Receive's certificate, where the URL's host isn't on it, such as an IP address
				// +ui:advanced
				// +ui:label=Server Name
				// +ui:placeholder=thanos-receive.monitoring.svc
				serverName?: string
			}
		}
	}
	// +usage=CPU and memory for each Prometheus replica. Default: none set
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
	// +usage=Run the operator, Prometheus, Alertmanager, kube-state-metrics and Grafana only on nodes with these labels. node-exporter runs on every node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the operator, Prometheus, Alertmanager, kube-state-metrics and Grafana tolerate, so they can run on nodes kept for them. node-exporter runs on every node and tolerates every taint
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
	// +usage=Kubernetes affinity rules for the operator, Prometheus, Alertmanager, kube-state-metrics and Grafana, as in a pod spec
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
	// +usage=PriorityClass for the operator, Prometheus, Alertmanager, kube-state-metrics and Grafana
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull every image from instead of quay.io, registry.k8s.io and docker.io, such as a mirror. Each image keeps its path under it, such as prometheus/prometheus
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
