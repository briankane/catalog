parameter: {
	// +usage=Fluent Operator chart version, exact, at 4.5.0 or later. A range is refused, since the CRDs Job applies one release's CRDs, read from the operator's own tag for that chart
	// +ui:label=Fluent Operator Chart Version
	// +ui:placeholder=4.5.0
	// +ui:optionsFrom=chart:https://fluent.github.io/helm-charts/fluent-operator
	version: *"4.5.0" | string
	// +usage=Where the CRDs Job downloads the operator's CRDs, as this URL, then the operator's tag (v and its version, such as v3.12.0), then /charts/fluent-operator/crds/. Default: the fluent/fluent-operator repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/fluent/fluent-operator
	crdsURL: *"https://raw.githubusercontent.com/fluent/fluent-operator" | =~"^https?://"
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster, each with an agent on every node
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Fluent Bit version the agents run, as a tag of ghcr.io/fluent/fluent-operator/fluent-bit, such as 5.2.2. Default: the chart's own, 5.2.1 on chart 4.5.0
	// +ui:advanced
	// +ui:label=Fluent Bit Version
	// +ui:placeholder=5.2.1
	fluentBitImage?: =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=Where every pod's logs go, as well as to any sinks a team's own pipeline adds. Each is one Fluent Bit output, written by the addon in its own namespace; teams can't change them. Credentials are named, never given: each is a key of the Secret credentialsSecret names
	// +ui:label=Outputs
	// +ui:rowKey=name
	// +ui:itemLabel=name
	outputs?: [...{
		// +usage=Names the output, in its ClusterOutput and in Fluent Bit's metrics
		// +ui:label=Name
		// +ui:placeholder=loki
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,40}$"
		// +usage=Where it sends: loki, opentelemetry (OTLP over HTTP, such as an OpenTelemetry Collector or ClickStack), elasticsearch, opensearch, http (JSON lines to any endpoint), s3, datadog, splunk (HTTP Event Collector), forward (to Fluentd, Fluent Bit or Vector) or stdout (the agents' own log, for a first look)
		// +ui:label=Type
		// +ui:optionLabel=loki:Loki
		// +ui:optionLabel=opentelemetry:OpenTelemetry
		// +ui:optionLabel=elasticsearch:Elasticsearch
		// +ui:optionLabel=opensearch:OpenSearch
		// +ui:optionLabel=http:HTTP
		// +ui:optionLabel=splunk:Splunk
		// +ui:optionLabel=datadog:Datadog
		// +ui:optionLabel=forward:Forward
		// +ui:optionLabel=s3:S3
		// +ui:optionLabel=stdout:stdout
		type: *"loki" | "opentelemetry" | "elasticsearch" | "opensearch" | "http" | "s3" | "datadog" | "splunk" | "forward" | "stdout"
		// +usage=Send only these namespaces' logs. Leave empty for every namespace's
		// +ui:label=Namespaces
		namespaces?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
		if type != "s3" && type != "stdout" {
			// +usage=Host to send to, such as loki.o11y-system.svc. Default for datadog: http-intake.logs.datadoghq.com
			// +ui:label=Host
			// +ui:placeholder=loki.o11y-system.svc
			host?: =~"^[A-Za-z0-9]([-.A-Za-z0-9]*[A-Za-z0-9])?$"
			// +usage=Port to send to. Default: the type's own, 3100 for loki, 4318 for opentelemetry, 9200 for elasticsearch and opensearch, 8088 for splunk, 24224 for forward, 443 for datadog, 80 for http
			// +ui:label=Port
			port?: int & >=1 & <=65535
			// +usage=Connect over TLS, checking the server's certificate
			// +ui:label=TLS
			tls: *false | bool
		}
		if type == "loki" || type == "http" || type == "opentelemetry" {
			// +usage=Path to send to. Default: /loki/api/v1/push for loki, /v1/logs for opentelemetry, / for http
			// +ui:label=Path
			// +ui:placeholder=/v1/logs
			path?: =~"^/[^\\s]*$"
		}
		if type == "elasticsearch" || type == "opensearch" {
			// +usage=Index to write to. Default: fluent-bit
			// +ui:label=Index
			// +ui:placeholder=fluent-bit
			index?: =~"^[a-z0-9][-_.a-z0-9]*$"
		}
		if type == "loki" {
			// +usage=Loki labels, as name=value, where a value may read the record, such as app=$kubernetes['labels']['app']. Default: namespace, app and component, from the pod's namespace and its KubeVela labels
			// +ui:label=Labels
			labels?: [...=~"^[A-Za-z_][A-Za-z0-9_]*=."]
		}
		if type == "opentelemetry" || type == "http" {
			// +usage=Request headers that are not credentials, such as a tenant name. A credential header is refused: Fluent Bit can read one only from the agents' environment, which every team's Secret values can name
			// +ui:label=Headers
			headers?: [=~"^[A-Za-z0-9][-A-Za-z0-9]*$"]: =~"^[^$\n]*$"
		}
		if type == "s3" {
			// +usage=Bucket to write to, as the agents' own cloud identity (IRSA, Pod Identity, a node role), or with none on an endpoint that needs none
			// +ui:label=Bucket
			bucket: =~"^[a-z0-9][-.a-z0-9]{1,61}[a-z0-9]$"
			// +usage=The bucket's region, such as eu-west-1
			// +ui:label=Region
			region: =~"^[a-z0-9-]+$"
			// +usage=An S3-compatible endpoint, such as a MinIO or SeaweedFS service, instead of AWS
			// +ui:label=Endpoint
			// +ui:placeholder=http://seaweedfs-s3.storage.svc:8333
			endpoint?: =~"^https?://"
		}
		if type == "datadog" {
			// +usage=Service name each log carries in Datadog
			// +ui:label=Service
			service?: =~"^[-A-Za-z0-9_:,./]+$"
			// +usage=Tags each log carries in Datadog, comma separated, such as env:prod,team:platform
			// +ui:label=Tags
			tags?: =~"^[-A-Za-z0-9_:,./]+$"
		}
		if type == "splunk" {
			// +usage=Splunk index to write to. Default: the token's own
			// +ui:label=Index
			index?: =~"^[a-z0-9][-_.a-z0-9]*$"
		}
		if type != "stdout" && type != "s3" {
			// +usage=Which keys of credentialsSecret hold this output's credentials. Credentials themselves are never parameters
			// +ui:label=Credentials
			credentials?: {
				// +usage=For each credential the type takes, the Secret's key holding it: httpUser and httpPassword (loki, opentelemetry, elasticsearch, opensearch, http, splunk), bearerToken and tenantID (loki), cloudAuth (elasticsearch), apiKey (datadog), splunkToken (splunk), username and password (forward)
				// +ui:label=Keys
				keys: [=~"^(httpUser|httpPassword|bearerToken|tenantID|cloudAuth|apiKey|splunkToken|username|password)$"]: =~"^[-._a-zA-Z0-9]+$"
			}
		}
	}]
	// +usage=The Secret in the fluent namespace that outputs' credentials are read from, by the keys each names. The agents and the outputs without credentials start without it; the outputs with credentials wait for it, with every key they name, on the hub. Make it with kubectl create secret generic -n fluent, or as a fluent-bit-output-credentials Config in the fluent namespace
	// +ui:label=Credentials Secret
	// +ui:placeholder=fluent-bit-output-credentials
	credentialsSecret: *"fluent-bit-output-credentials" | =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
	// +usage=Let teams send their own namespace's logs to sinks of their own, with the fluent-bit/v1alpha1/pipeline component, and parse or drop a component's logs with the fluent-bit/v1alpha1/logs trait. A team reads only its own namespace. Off, the agents read no team's pipeline and the definitions aren't installed
	// +ui:label=Team Pipelines
	teamPipelines: *true | bool
	// +usage=Which of each pod's metadata every log carries
	// +ui:label=Pod Metadata
	podMetadata: {
		// +usage=The pod's labels, KubeVela's app.oam.dev/name and app.oam.dev/component among them, which outputs and drop rules can read
		// +ui:label=Labels
		labels: *true | bool
		// +usage=The pod's annotations. Off, the agents still read the addon's own drop annotations, then remove them
		// +ui:label=Annotations
		annotations: *false | bool
	}
	// +usage=Let a pod pick a parser for its own logs with the fluentbit.io/parser annotation, or keep them out with fluentbit.io/exclude, as the fluent-bit/v1alpha1/logs trait writes. A JSON line is parsed either way
	// +ui:label=Pod Directives
	podDirectives: *true | bool
	// +usage=Collect each node's kubelet and container runtime logs from systemd's journal too. Off by default, as k3s and most managed nodes don't keep them where the agent looks
	// +ui:label=Node Logs
	nodeLogs: *false | bool
	// +usage=How the agents hold logs on their way to the outputs
	// +ui:advanced
	// +ui:label=Buffer
	buffer: {
		// +usage=filesystem keeps what an output hasn't taken yet on each node's disk, so a slow or down output, or a restart, loses nothing that fits; memory holds it in each agent and pauses reading the node's logs when full
		// +ui:label=Type
		type: *"filesystem" | "memory"
		// +usage=How much each platform output may hold on a node's disk before the oldest goes, with filesystem buffering
		// +ui:label=Output Limit
		// +ui:placeholder=1G
		outputLimit: *"1G" | =~"^[0-9]+[KMG]$"
	}
	// +usage=Join multi-line logs, such as Go, Python and Java stack traces, into one record each, by Fluent Bit's built-in rules for those languages
	// +ui:label=Multiline
	multiline: *false | bool
	// +usage=How much the agents log about themselves
	// +ui:advanced
	// +ui:label=Log Level
	logLevel: *"info" | "debug" | "trace" | "warning" | "error" | "off"
	// +usage=Have Prometheus scrape the agents and the operator, with ServiceMonitors
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=CPU and memory for each agent. Default: the chart's, 10m and 25Mi requested, 500m and 200Mi at most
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
	// +usage=Run the agents only on nodes with these labels. An agent reads only its own node's logs, so leave it empty to collect from every node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the agents tolerate. Default: every taint, so every node's logs are collected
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
	// +usage=Kubernetes affinity rules for the agents, as in a pod spec. Default: the chart's, every node but KubeEdge's edge nodes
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
	}
	// +usage=PriorityClass for the agents, such as system-node-critical, so they are the last evicted from a busy node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=CPU and memory for the operator. Default: the chart's, 100m and 20Mi requested, 100m and 60Mi at most
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Operator Resources
	operatorResources?: {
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
	// +usage=Registry to pull the operator's and the agents' images from instead of ghcr.io, such as a mirror. Each keeps its path under it, such as fluent/fluent-operator/fluent-bit
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: =~"^[^/\\s]+(/[^\\s]+)?$"
	// +usage=Secrets in the fluent namespace holding the credentials to pull the images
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
