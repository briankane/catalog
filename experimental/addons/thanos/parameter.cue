parameter: {
	// +usage=Thanos chart version, exact or a range within one minor, at 0.55.0 or later: 0.55.0 changed every selector. A range upgrades Thanos whenever a newer chart in it is published, hence the exact default
	// +ui:label=Thanos Chart Version
	// +ui:placeholder=0.55.0
	// +ui:optionsFrom=chart:https://thanos-community.github.io/helm-charts/thanos
	version: *"0.55.0" | string
	// +usage=Namespace Thanos runs in. Default: monitoring, the prometheus addon's, so the bucket Secret serves both and Query finds the hub's sidecar
	// +ui:label=Namespace
	// +ui:placeholder=monitoring
	namespace: *"monitoring" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Clusters to run Thanos on. Default: the hub alone. With objectStorage, one cluster only, since two Compactors on one bucket corrupt it
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters: *["local"] | [...string]
	// +usage=The bucket the clusters' Prometheus sidecars, or Receive, upload blocks to. With it, the Store Gateway serves the bucket's history to Query and the Compactor compacts, downsamples and expires it. Leave it out for Query alone, over the live data of the sidecars it can reach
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
			// +usage=A Secret in the addon's namespace holding the access key, such as the one a seaweedfs bucket writes. Leave it out to use the pod's own cloud identity, such as IAM roles for service accounts on EKS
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
		// +usage=A Secret in the addon's namespace holding a whole Thanos objstore config, for GCS, Azure, Swift or any other store Thanos reads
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
	// +usage=Run Thanos Receive, which takes every sample the clusters' Prometheus send it by remote write and uploads it to the bucket, so every cluster's data is live on the hub. Needs objectStorage. Turn on the prometheus addon's thanos.receive on each cluster to send to it
	// +ui:label=Receive
	receive?: {
		// +usage=How many Receive pods share the samples, by a hash ring. Default: 1
		// +ui:label=Replicas
		replicas: *1 | int & >=1
		// +usage=How many Receive pods keep each sample. A write succeeds once a majority of them have it, so 3 replicas at 3 keep writes going while one is down. Default: 1
		// +ui:label=Replication Factor
		replicationFactor: *1 | int & >=1
		// +usage=How the clusters reach Receive's remote-write port, 10908: ClusterIP, from the hub alone; LoadBalancer or NodePort, from other clusters, which needs tls. A Gateway or Ingress that ends TLS would drop the client certificate Receive checks
		// +ui:label=Service
		service: *"ClusterIP" | "LoadBalancer" | "NodePort"
		if service == "NodePort" {
			// +usage=The node port for remote write. Default: one Kubernetes picks
			// +ui:label=Node Port
			nodePort?: int & >=30000 & <=32767
		}
		// +usage=Serve remote write over TLS and take only clients with a certificate signed by its CA: a kubernetes.io/tls Secret in the addon's namespace that also holds ca.crt, as cert-manager writes them. Each cluster's Prometheus signs in with a certificate of its own from that CA
		// +ui:label=TLS
		tls?: {
			// +usage=The Secret's name
			// +ui:label=Secret
			// +ui:placeholder=thanos-receive-tls
			secret: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		}
	}
	// +usage=Read the hub's own Prometheus through its sidecar, from the prometheus addon with thanos on, for the last two hours the bucket doesn't have yet
	// +ui:label=Hub Prometheus
	// +ui:requiresAddon=prometheus
	hubPrometheus: *true | bool
	// +usage=More Store API addresses for Query to read, such as a spoke's sidecar or Query the hub can reach, as host:port or dnssrv+ and a DNS name. The Store API is plain gRPC unless TLS is set through values
	// +ui:advanced
	// +ui:label=Endpoints
	// +ui:placeholder=10.0.4.12:10901
	endpoints?: [...string]
	if objectStorage != _|_ {
		// +usage=How long the Compactor keeps each resolution in the bucket, as a number and a unit: d, w or y. 0d keeps it for good
		// +ui:label=Retention
		retention: {
			// +usage=Raw samples. Default: 30d
			// +ui:label=Raw
			// +ui:placeholder=30d
			raw: *"30d" | =~"^[0-9]+(d|w|y)$"
			// +usage=Five-minute downsampled data. Default: 90d
			// +ui:label=Five Minutes
			// +ui:placeholder=90d
			fiveMinutes: *"90d" | =~"^[0-9]+(d|w|y)$"
			// +usage=One-hour downsampled data. Default: 365d
			// +ui:label=One Hour
			// +ui:placeholder=365d
			oneHour: *"365d" | =~"^[0-9]+(d|w|y)$"
		}
	}
	// +usage=Volumes for the Store Gateway's index cache, the Compactor's scratch space and Receive's samples before upload
	// +ui:label=Storage
	storage: {
		// +usage=Size of each volume, set when the volume is made. Default: 10Gi
		// +ui:label=Size
		// +ui:type=Memory
		// +ui:placeholder=10Gi
		size: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass for the volumes. Default: the cluster's default class
		// +ui:label=Storage Class
		storageClassName?: string
	}
	// +usage=Replicas of Query and the Store Gateway. The Compactor is always one
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=A PodDisruptionBudget for every Thanos component, so draining a node never takes them all. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Run Query Frontend in front of Query, which splits long range queries and caches their results
	// +ui:advanced
	// +ui:label=Query Frontend
	queryFrontend: *false | bool
	// +usage=Ship a Thanos data source, uid thanos, for the grafana addon's Grafana to load, beside its default Prometheus one
	// +ui:label=Grafana Data Source
	// +ui:requiresAddon=grafana
	grafanaDatasource: *true | bool
	// +usage=ServiceMonitors for every Thanos component and the chart's alerting rules, for the prometheus addon's Prometheus to pick up. Needs its CRDs
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=CPU and memory for every Thanos pod. Per component through values. Default: none set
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
	// +usage=Run every Thanos pod only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints every Thanos pod tolerates, so they can run on nodes kept for them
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
	// +usage=Kubernetes affinity rules for every Thanos pod, as in a pod spec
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
	// +usage=PriorityClass for every Thanos pod
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull the Thanos image from instead of quay.io, such as a mirror. The image keeps its path under it, thanos/thanos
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
