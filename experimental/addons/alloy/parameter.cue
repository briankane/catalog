parameter: {
	// +usage=Alloy chart version, exact, at 1.5.0 (Alloy v1.12.0) or later: the chart's, and the release whose PodLogs CRD the addon applies. A range is refused on every installer, since the CRD comes from one release
	// +ui:label=Alloy Chart Version
	// +ui:placeholder=1.16.1
	// +ui:optionsFrom=chart:https://grafana.github.io/helm-charts/alloy
	version: *"1.16.1" | string
	// +usage=Where the CRDs Job downloads the PodLogs CRD, as this URL, then /helm-chart/ and the version, then /operations/helm/charts/alloy/charts/crds/crds/monitoring.grafana.com_podlogs.yaml. Default: the grafana/alloy repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/grafana/alloy
	crdsURL: *"https://raw.githubusercontent.com/grafana/alloy" | =~"^https?://"
	// +usage=Namespace Alloy runs in. Apps send OTLP to http://alloy.NAMESPACE:4317, so the otlp trait reads the same name. Default: alloy
	// +ui:label=Namespace
	// +ui:placeholder=alloy
	namespace: *"alloy" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Deploy to the named clusters, each labelling its signals cluster=NAME. Leave empty to deploy to every cluster, with no cluster label unless each cluster has the alloy-cluster ConfigMap the docs show
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Pod logs, to Loki
	// +ui:section=Logs
	// +ui:label=Logs
	logs: {
		// +usage=Which pods' logs Alloy sends: all, every pod on every node, read from the node's log files; selected, only the components with the alloy/v1alpha1/pod-logs trait, read through the Kubernetes API; off, none, as beside the vector addon, which collects them itself
		// +ui:label=Collect
		// +ui:optionLabel=all:Every pod's logs
		// +ui:optionLabel=selected:Only components with the pod-logs trait
		// +ui:optionLabel=off:No pod logs
		collect: *"all" | "selected" | "off"
		// +usage=The Loki that pod logs, and Kubernetes events with events on, are pushed to
		// +ui:label=Loki
		loki: {
			// +usage=Loki's push URL. Default: the loki addon's, in o11y-system
			// +ui:label=URL
			// +ui:placeholder=http://loki.o11y-system:3100/loki/api/v1/push
			url: *"http://loki.o11y-system:3100/loki/api/v1/push" | =~"^https?://"
			// +usage=Loki tenant to write as, sent as X-Scope-OrgID. Leave empty for a Loki with one tenant, as the loki addon's
			// +ui:label=Tenant ID
			tenantID?: =~"^[^\"\\\\]+$"
			// +usage=How Alloy signs in to Loki: none; basic, with the keys loki-username and loki-password of the credentials Secret; bearer, with its key loki-token
			// +ui:label=Auth
			auth: *"none" | "basic" | "bearer"
		}
		// +usage=Label each line's namespace goes in. Set the loki addon's retention.namespaceLabel to the same, for retention per namespace
		// +ui:advanced
		// +ui:label=Namespace Label
		// +ui:placeholder=namespace
		namespaceLabel: *"namespace" | =~"^[a-zA-Z_][a-zA-Z0-9_]*$"
	}
	// +usage=Send every Kubernetes event on each cluster to Loki, from one more Alloy, a Deployment of one replica called alloy-events. Leave the loki addon's own events off where this is on, or each event on that cluster lands twice
	// +ui:section=Logs
	// +ui:label=Kubernetes Events
	events: *false | bool
	// +usage=Take OTLP traces from apps on each node and forward them to Tempo, Jaeger or any OTLP collector. Apps reach the Alloy on their own node at http://alloy.NAMESPACE:4317 (gRPC) or 4318 (HTTP), as the alloy/v1alpha1/otlp trait sets
	// +ui:section=Traces
	// +ui:label=Traces
	traces?: {
		// +usage=Where traces go: an OTLP endpoint, host and port for gRPC, such as tempo.tempo:4317, or a URL for HTTP, such as http://jaeger.jaeger:4318
		// +ui:label=Endpoint
		// +ui:placeholder=tempo.tempo:4317
		url: =~"^[^\"\\\\ ]+$"
		// +usage=OTLP over gRPC or HTTP
		// +ui:label=Protocol
		protocol: *"grpc" | "http"
		// +usage=Send without TLS, as to a collector in the cluster
		// +ui:label=Insecure
		insecure: *false | bool
		// +usage=How Alloy signs in: none; basic, with the keys traces-username and traces-password of the credentials Secret; bearer, with its key traces-token
		// +ui:label=Auth
		auth: *"none" | "basic" | "bearer"
	}
	// +usage=Pull pprof profiles from the pods the alloy/v1alpha1/profiles trait marks, on each node, and push them to Pyroscope
	// +ui:section=Profiles
	// +ui:label=Profiles
	profiles?: {
		// +usage=Pyroscope's URL
		// +ui:label=URL
		// +ui:placeholder=http://pyroscope.pyroscope:4040
		url: *"http://pyroscope.pyroscope:4040" | =~"^https?://"
		// +usage=Pyroscope tenant to write as, sent as X-Scope-OrgID. Leave empty for one tenant
		// +ui:label=Tenant ID
		tenantID?: =~"^[^\"\\\\]+$"
		// +usage=How Alloy signs in: none; basic, with the keys profiles-username and profiles-password of the credentials Secret; bearer, with its key profiles-token
		// +ui:label=Auth
		auth: *"none" | "basic" | "bearer"
	}
	// +usage=Scrape every ServiceMonitor and PodMonitor on the cluster and remote-write the samples to a central Prometheus. Only where this cluster runs no Prometheus of its own, or both scrape every target. Needs the Prometheus operator's CRDs on the cluster
	// +ui:section=Metrics
	// +ui:label=Metrics
	metrics?: {
		// +usage=The remote write URL, such as a central Prometheus's /api/v1/write, which must have its remote write receiver on
		// +ui:label=Remote Write URL
		// +ui:placeholder=http://prometheus-prometheus.monitoring:9090/api/v1/write
		url: =~"^https?://"
		// +usage=How Alloy signs in: none; basic, with the keys metrics-username and metrics-password of the credentials Secret; bearer, with its key metrics-token
		// +ui:label=Auth
		auth: *"none" | "basic" | "bearer"
	}
	// +usage=The Secret in the Alloy namespace holding the sinks' credentials, by the keys each Auth names. Enabling doesn't wait for it: Alloy reads it as its pods start, so restart them after making or changing it
	// +ui:advanced
	// +ui:label=Credentials Secret
	credentialsSecret: *"alloy-sink-credentials" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	// +usage=A ServiceMonitor for Alloy's own metrics, for the prometheus addon to scrape
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=CPU and memory for the Alloy on each node. Default: none set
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
	// +usage=Run Alloy only on nodes with these labels. A node without one has no logs, profiles or OTLP endpoint collected
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints Alloy tolerates, so it runs on tainted nodes too. A node it can't run on has no logs, profiles or OTLP endpoint collected, so add the taints of every node pool kept for something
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
	// +usage=Kubernetes affinity rules for Alloy, as in a pod spec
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
	// +usage=PriorityClass for Alloy, such as system-node-critical, so a full node doesn't evict it first
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull Alloy's images from instead of docker.io and quay.io, such as a mirror. Each image keeps its path under it, such as grafana/alloy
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
}
