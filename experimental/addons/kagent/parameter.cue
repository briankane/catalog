parameter: {
	// +usage=Which kagent to run: 0.10, where each agent is a Deployment, with the kagent/v1alpha1 definitions; or 1.x, where agents run in gVisor or microVM sandboxes on Agent Substrate, with the kagent/v2alpha1 definitions. 1.x needs the agent-substrate addon and Kubernetes 1.35 or later, and nothing carries over from 0.10: switching is a cutover, disabling the addon first, as the upgrading guide shows
	// +ui:label=Line
	// +ui:optionLabel=0.10:kagent 0.10
	// +ui:optionLabel=1.x:kagent 1.x on Agent Substrate
	line: *"0.10" | "1.x"
	// +usage=Chart version of both kagent charts (kagent-crds and kagent), within the line. Default: 0.10.7 on line 0.10, 1.0.2 on line 1.x. The vela installer pulls the charts from an OCI registry, so it takes an exact version. With installWith flux or argo it may be a range within one 0.x minor on line 0.10, such as ~0.10.7, or within 1.x, such as ~1.0.2, which upgrades kagent whenever a newer chart in it is published
	// +ui:label=kagent Chart Version
	// +ui:placeholder=0.10.7
	version?: string
	// +usage=Namespace to install kagent into. Its UI, built-in tool server and default model live here. Line 1.x installs into kagent alone, the namespace the agent-substrate addon lets call its API
	// +ui:label=Namespace
	namespace: *"kagent" | string
	// +usage=Deploy to the named clusters. Default: the hub alone (local), since every cluster needs its own model Secret, and on line 1.x its own Agent Substrate
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Replicas of each kagent Deployment: the controller, the UI, the tool server, and on line 0.10 kmcp
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Keep the controller, UI and tool server available through node drains, with a PodDisruptionBudget each. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Expose the controller's metrics, over HTTPS on port 8443, for Prometheus to scrape
	// +ui:label=Monitoring
	monitoring: *false | bool
	// +usage=The model kagent's UI and default agents use: the ModelConfig default-model-config in kagent's namespace. Its API key is read from a Secret you create there, never from a parameter
	// +ui:label=Default Model
	defaultModel: {
		// +usage=Model provider. Mistral needs line 1.x
		// +ui:label=Provider
		provider: *"OpenAI" | "Anthropic" | "AzureOpenAI" | "Gemini" | "Ollama" | "Mistral"
		// +usage=Model name. Default: the chart's for the provider, such as gpt-4.1-mini for OpenAI and llama3.2 for Ollama
		// +ui:label=Model
		// +ui:placeholder=gpt-4.1-mini
		model?: string
		// +usage=Secret in kagent's namespace holding the provider's API key. Default: the chart's for the provider, such as Secret kagent-openai with key OPENAI_API_KEY for OpenAI. Ollama takes none
		// +ui:label=API Key Secret
		secret?: {
			// +usage=Name of the Secret
			// +ui:label=Name
			// +ui:placeholder=kagent-openai
			name: string
			// +usage=Key in the Secret holding the API key
			// +ui:label=Key
			// +ui:placeholder=OPENAI_API_KEY
			key: string
		}
		// +usage=Address of the Ollama server, with provider Ollama. Default: host.docker.internal:11434
		// +ui:label=Ollama Host
		// +ui:placeholder=host.docker.internal:11434
		ollamaHost?: string
		// +usage=The Azure OpenAI resource, with provider AzureOpenAI
		// +ui:label=Azure OpenAI
		azure?: {
			// +usage=Endpoint of the Azure OpenAI resource
			// +ui:label=Endpoint
			// +ui:placeholder=https://example.openai.azure.com
			endpoint: string
			// +usage=Deployment of the model in the resource
			// +ui:label=Deployment
			deployment?: string
			// +usage=Azure OpenAI API version. Default: the chart's, 2023-05-15
			// +ui:label=API Version
			// +ui:placeholder=2024-10-21
			apiVersion?: string
		}
	}
	if line == "0.10" {
		// +usage=Built-in agents to run, each a kagent Agent in kagent's namespace on the default model. Their tool lists name write tools, which the tool server offers only with toolServer.access admin; observability brings the Grafana MCP server too. Default: none
		// +ui:label=Built-in Agents
		builtinAgents?: [...("k8s" | "kgateway" | "istio" | "promql" | "observability" | "argo-rollouts" | "helm" | "cilium-policy" | "cilium-manager" | "cilium-debug")]
	}
	if line == "1.x" {
		// +usage=The WorkerPool kagent's own agents run on, kagent-default in kagent's namespace. Agents in other namespaces run on a pool in theirs, an agent-substrate/v1alpha1/worker-pool component
		// +ui:label=Workers
		workers: {
			// +usage=Sandbox class: gvisor runs on any Linux node; microvm needs nodes with /dev/kvm and a microvm SandboxConfig
			// +ui:label=Class
			// +ui:optionLabel=gvisor:gVisor
			// +ui:optionLabel=microvm:microVM
			class: *"gvisor" | "microvm"
			// +usage=Worker pods, each hosting many sandboxes
			// +ui:label=Replicas
			replicas: *1 | int & >=0
			// +usage=Worker image. Default: ghcr.io/kagent-dev/substrate/ateworker-gvisor or ateworker-microvm at v1.0.1, the Substrate the agent-substrate addon installs
			// +ui:advanced
			// +ui:label=Image
			// +ui:placeholder=ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.1
			image?: string
			// +usage=CPU and memory for each worker pod, shared by the sandboxes on it
			// +ui:label=Resources
			resources?: {
				// +usage=What each worker is guaranteed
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
				// +usage=The most each worker may use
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
			// +usage=Run the workers only on nodes with these labels, such as a node pool kept for sandboxes
			// +ui:advanced
			// +ui:label=Node Selector
			nodeSelector?: [string]: string
			// +usage=Taints the workers tolerate, such as ate.dev/sandboxClass on nodes kept for sandboxes
			// +ui:advanced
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
		}
		// +usage=Default Harnesses to make in kagent's namespace, each a runtime agents can name: kagent, claude (Claude Code) or codex (Codex), named kagent-default, claude-default and codex-default, on the workers above. Default: kagent
		// +ui:label=Harnesses
		harnesses?: [...("kagent" | "claude" | "codex")]
		// +usage=Where the default Harnesses snapshot their agents when idle: a bucket path in the object store the agent-substrate addon names. The default is the bucket of its bundled RustFS
		// +ui:label=Snapshot Location
		// +ui:placeholder=s3://ate-snapshots/kagent/
		snapshotLocation: *"s3://ate-snapshots/kagent/" | string
		// +usage=CPU and memory each agent's sandbox gets, unless its Harness says otherwise
		// +ui:label=Runtime Defaults
		runtimeDefaults: {
			// +usage=CPU, in cores (1) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu: *"1" | string & =~"^[0-9]+(\\.[0-9]+)?m?$"
			// +usage=Memory, with a suffix such as Mi or Gi
			// +ui:type=Memory
			memory: *"1Gi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=Run kagent's UI
		// +ui:label=UI
		ui: *true | bool
	}
	// +usage=The built-in tool server, kagent-tools, which gives agents Kubernetes, Helm, Istio, Argo, Cilium and Prometheus tools. What an agent can do is what the tool servers it is granted can do
	// +ui:label=Tool Server
	toolServer: {
		// +usage=How much the tool server may do: read, a read-only ClusterRole that cannot read Secrets, without its shell and write tools; admin, the chart's default, every verb on every resource and a shell in its pod; or off, no tool server
		// +ui:label=Access
		access: *"read" | "admin" | "off"
		// +usage=Tool groups to offer. Default: every group
		// +ui:label=Groups
		groups?: [...("k8s" | "helm" | "istio" | "argo" | "cilium" | "prometheus" | "kubescape" | "utils")]
		// +usage=Let the read-only tool server read Secrets too
		// +ui:label=Read Secrets
		readSecrets: *false | bool
		// +usage=Share the tool server with agents in other namespaces. On line 0.10 through a second RemoteMCPServer, kagent-shared-tool-server; on line 1.x through the chart's own, kagent-tool-server. Default: agents in kagent's namespace alone. Agents still name each tool they use, with the tool-access trait
		// +ui:label=Share With
		shareWith?: {
			// +usage=Selector shares it with namespaces carrying namespaceLabels; All with every namespace
			// +ui:label=From
			from: *"Selector" | "All"
			// +usage=Labels a namespace must carry, with from Selector
			// +ui:label=Namespace Labels
			namespaceLabels?: [string]: string
		}
	}
	// +usage=Namespaces kagent watches for agents, models and tool servers, with Roles in each instead of ClusterRoles. kagent's own namespace is always included. Default: every namespace
	// +ui:advanced
	// +ui:label=Watch Namespaces
	watchNamespaces?: [...string]
	if line == "0.10" {
		// +usage=Where kagent keeps sessions and memory. Default: a bundled PostgreSQL, for trying kagent: its password is fixed and it has no TLS
		// +ui:advanced
		// +ui:label=Database
		database: {
			// +usage=An external PostgreSQL, its connection URL read from a Secret in kagent's namespace
			// +ui:label=External
			external?: {
				// +usage=Secret holding the connection URL, such as postgres://kagent:password@db:5432/kagent?sslmode=require
				// +ui:label=Secret Name
				secretName: string
				// +usage=Key in the Secret holding the URL. Default: url
				// +ui:label=Key
				key: *"url" | string
			}
			// +usage=Size of the bundled PostgreSQL's volume
			// +ui:label=Storage
			storage: *"500Mi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass of the bundled PostgreSQL's volume. Default: the cluster's default
			// +ui:label=Storage Class Name
			storageClassName?: string
		}
	}
	if line == "1.x" {
		// +usage=The PostgreSQL kagent 1.x keeps sessions, tasks and memory in: an owner and a read/write role, a schema, and a login for each. Connection strings and passwords never pass through the addon
		// +ui:label=Database
		database: {
			// +usage=cloudnative-pg, a PostgreSQL cluster in kagent's namespace from the cloudnative-pg addon, which is then enabled with this one, set up and kept by it; or external, one you prepare, whose connection strings the addon reads from two Secrets in kagent's namespace, as the addon's guide shows. Default: cloudnative-pg
			// +ui:label=Provider
			// +ui:optionLabel=cloudnative-pg:CloudNativePG
			// +ui:optionLabel=external:External
			provider: *"cloudnative-pg" | "external"
			if provider == "cloudnative-pg" {
				// +usage=PostgreSQL instances: one primary, the rest streaming replicas that take over if it fails. Default: 1
				// +ui:label=Instances
				instances: *1 | int & >=1
				// +usage=Size of each instance's volume. Default: 10Gi
				// +ui:label=Storage Size
				// +ui:type=Memory
				storageSize: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				// +usage=StorageClass for the volumes. Default: the cluster's default class
				// +ui:advanced
				// +ui:label=Storage Class
				storageClass?: string
			}
			if provider == "external" {
				// +usage=A PostgreSQL you run, reached through connection strings in Secrets
				// +ui:label=External
				external: {
					// +usage=Secret holding the owner login's connection string, under the key ownerConnectionString. The owner creates the schema and runs migrations
					// +ui:label=Owner Secret
					ownerSecret: *"kagent-postgres-owner" | string
					// +usage=Secret holding the read/write login's connection string, under the key readWriteConnectionString, used for every query
					// +ui:label=Read/Write Secret
					readWriteSecret: *"kagent-postgres-readwrite" | string
					// +usage=Role the owner login assumes on each connection
					// +ui:advanced
					// +ui:label=Owner Role
					ownerRole: *"kagent_owner" | string
					// +usage=Role the read/write login assumes on each connection
					// +ui:advanced
					// +ui:label=Read/Write Role
					readWriteRole: *"kagent_readwrite" | string
					// +usage=Schema kagent's tables live in
					// +ui:advanced
					// +ui:label=Schema
					schema: *"kagent" | string
					// +usage=Sign in with Agent Substrate's pod certificates instead of passwords: the connection strings then name the files under /run/postgres.podcert.ate.dev, and the agent-substrate addon's clients must grant kagent's controller its database users
					// +ui:advanced
					// +ui:label=Client Certificates
					clientCertificate: *false | bool
				}
			}
		}
	}
	// +usage=Long-term memory for agents, stored as vectors, on a PostgreSQL with the pgvector extension. Line 0.10 needs database.external for it
	// +ui:advanced
	// +ui:label=Agent Memory
	memory: *false | bool
	// +usage=Export kagent's traces over OTLP
	// +ui:advanced
	// +ui:label=Tracing
	tracing?: {
		// +usage=OTLP endpoint of a collector: gRPC on line 0.10, an http or https URL on line 1.x
		// +ui:label=Endpoint
		// +ui:placeholder=http://otel-collector.observability:4317
		endpoint: string
	}
	// +usage=Keep kagent's CRDs, and so every agent, model and MCP server, when the addon is disabled
	// +ui:advanced
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool

	// +usage=CPU and memory for kagent's controller and UI pods. On line 0.10 each agent's pods are sized by the kagent/v1alpha1/agent-runtime trait; on line 1.x its sandbox by runtimeDefaults
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What each pod is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=128Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most each pod may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=2
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=512Mi
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run kagent's controller, UI, tool server, and on line 0.10 kmcp, only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints kagent's controller, UI, tool server and (line 0.10) kmcp pods tolerate, so they can run on nodes kept for them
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
	// +usage=Kubernetes affinity rules for kagent's controller, UI, tool server and kmcp pods, as in a pod spec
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
	// +usage=Registry to pull kagent's images from instead of ghcr.io (and docker.io for the bundled PostgreSQL), such as a mirror holding the same repositories
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in kagent's namespace holding the credentials to pull its images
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
