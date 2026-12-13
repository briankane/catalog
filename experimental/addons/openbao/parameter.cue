parameter: {
	// +usage=OpenBao chart version: exact, or a range within one 0.x minor at 0.30.0 or later, such as ~0.30.8. A range upgrades OpenBao whenever a newer chart in it is published, hence the exact default. Chart 0.30 runs OpenBao 2.7, whose configuration the addon writes
	// +ui:label=OpenBao Chart Version
	// +ui:optionsFrom=chart:https://openbao.github.io/openbao-helm/openbao
	version: *"0.30.8" | string
	// +usage=Namespace the server and the injector run in. Default: openbao
	// +ui:label=Namespace
	// +ui:placeholder=openbao
	namespace: *"openbao" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Deploy to the named clusters, each with an OpenBao of its own: its own unseal key and its own data. Default: the hub alone, one store for the fleet
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Run the OpenBao server. Set false for the injector alone, pointed at an OpenBao or a Vault you run elsewhere by externalAddress
	// +ui:label=Server
	server: *true | bool
	if !server {
		// +usage=Address of the OpenBao or Vault the injector's agents read from, with its scheme and port. Needed with server false
		// +ui:label=External Address
		// +ui:placeholder=https://vault.example.com:8200
		externalAddress?: =~"^https?://[^\\s/]+(/.*)?$"
	}
	// +usage=How the server unseals. static: with a key from a Secret, so it unseals by itself on every start and sets itself up at first start (kubernetes sign-in, the secret store, the apps and admin policies), with no human holding keys. Anyone who can read that Secret and the server's volume can read every secret, so keep the key somewhere you trust. shamir: the server starts sealed and uninitialized; you run bao operator init and unseal it by hand, then after every restart. It can't be changed after install
	// +ui:label=Unseal
	// +ui:optionLabel=static:Static key
	// +ui:optionLabel=shamir:Manual (Shamir)
	// +ui:docs=https://kubevela.io/addons/catalog/openbao/guide#unsealing
	unseal: *"static" | "shamir"
	// +usage=The Secret in vela-system holding the static unseal key, under the key key: 32 bytes as 64 hex characters, made before enabling, by hand (kubectl create secret generic openbao-unseal -n vela-system --from-literal=key=$(openssl rand -hex 32)) or by GitOps. The addon copies it beside the server. With none, the addon generates one there: back it up with kubectl get secret openbao-unseal -n openbao, as the data can't be read without it. Either way it stays when the addon is disabled, so enabling again opens the same data
	// +ui:advanced
	// +ui:label=Unseal Secret
	// +ui:showWhen=unseal == "static"
	unsealSecret: *"openbao-unseal" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	// +usage=A name for the unseal key, which OpenBao records with what it seals. Change it only when rotating the key, with the old one set as values.server.standalone or ha config's previous_key
	// +ui:advanced
	// +ui:label=Unseal Key ID
	// +ui:showWhen=unseal == "static"
	unsealKeyId: *"1" | =~"^[A-Za-z0-9_.-]+$"
	// +usage=Write an audit log of every request to the server's output, read with kubectl logs. Secret values in it are hashed
	// +ui:label=Audit Log
	audit: *true | bool
	// +usage=Run three or more servers in one raft cluster, one active and the rest on standby, with a PodDisruptionBudget, and two injectors. Needs replicas 3 or more, and a node for each server
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Number of servers: 1 without highAvailability, 3 or more with it, odd so a majority survives a loss
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=The server's volume, holding every secret, sealed. Default: a 10Gi claim of the cluster's default StorageClass
	// +ui:label=Storage
	storage: {
		// +usage=Size of each server's claim
		// +ui:label=Size
		// +ui:type=Memory
		size: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass of the claim. Default: the cluster's
		// +ui:label=Storage Class
		storageClass?: string
	}
	// +usage=Run the agent injector, which adds an agent to pods that ask for secrets (the openbao/v1alpha1/agent-inject trait) to write them into the pod as files
	// +ui:label=Injector
	injector: *true | bool
	// +usage=The agent image the injector adds to pods. Default: OpenBao's, the server's version. Set hashicorp/vault for Vault's own agent against a Vault server
	// +ui:advanced
	// +ui:label=Agent Image
	agentImage?: {
		// +usage=Registry of the image
		// +ui:label=Registry
		// +ui:placeholder=docker.io
		registry: *"quay.io" | string
		// +usage=Repository of the image
		// +ui:label=Repository
		// +ui:placeholder=hashicorp/vault
		repository: string
		// +usage=Tag of the image
		// +ui:label=Tag
		// +ui:placeholder=1.21.0
		tag: string
	}
	// +usage=Serve OpenBao's web UI on the server's port
	// +ui:label=UI
	ui: *true | bool
	// +usage=Expose the server and its UI through the Gateway API: the chart's HTTPRoute, on a Gateway that allows routes from the addon's namespace. Needs the Gateway API CRDs. The route carries plain HTTP to the server, so terminate TLS at the Gateway
	// +ui:label=Gateway
	// +ui:requiresAddon=gateway-api
	gateway?: {
		// +usage=The host name to serve OpenBao on
		// +ui:label=Host
		// +ui:placeholder=openbao.example.com
		host: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The Gateway to attach the route to
		// +ui:label=Gateway
		parentRef: {
			// +usage=The Gateway's name
			// +ui:label=Name
			name: string & !=""
			// +usage=The Gateway's namespace. Default: the addon's
			// +ui:label=Namespace
			namespace?: string
			// +usage=The Gateway's listener to attach to, such as https. Default: every listener that allows the route
			// +ui:label=Section Name
			sectionName?: string
		}
	}
	// +usage=Prometheus metrics: a ServiceMonitor for the server, the chart's alerting rules, and the metrics endpoint open without a token. Needs the Prometheus Operator CRDs
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Log level of the server and the injector
	// +ui:advanced
	// +ui:label=Log Level
	// +ui:optionLabel=trace:Trace
	// +ui:optionLabel=debug:Debug
	// +ui:optionLabel=info:Info
	// +ui:optionLabel=warn:Warn
	// +ui:optionLabel=error:Error
	logLevel: *"info" | "trace" | "debug" | "warn" | "error"
	// +usage=CPU and memory for each OpenBao server. Default: none set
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
	// +usage=Run the server and the injector only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the server and the injector tolerate, so they can run on nodes kept for them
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
	// +usage=Kubernetes affinity rules for the server and the injector, as in a pod spec. Set, they replace the chart's own, which keeps each server pod, and each injector pod, on a node of its own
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
	// +usage=PriorityClass for the server and the injector
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull every image from instead of quay.io and docker.io, such as a mirror. Each image keeps its path under it, such as openbao/openbao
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

	// --- shared secret source parameters: synced from hack/addon-secret-source/parameter.cue, do not edit ---
// +usage=Where the addon's credentials come from: config, a Secret named beside each credential that you make before or after enabling, by hand or as a Config in VelaUX or with vela config create (the default), or external-secrets, synced from a secret store by External Secrets. external-secrets needs the external-secrets addon 1.0.0 or later, and the store on every cluster this addon installs to
// +ui:section=Credentials
// +ui:label=Secret Source
// +ui:optionLabel=config:Secret or Config
// +ui:optionLabel=external-secrets:External Secrets
secretSource: *"config" | "external-secrets"
if secretSource == "external-secrets" {
	// +usage=The store the credentials come from. Each one's remote key is set beside the credential it replaces
	// +ui:section=Credentials
	// +ui:label=Secret Store
	secretStore: {
		// +usage=The store's name
		// +ui:label=Name
		// +ui:placeholder=platform
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=ClusterSecretStore, or a SecretStore in the namespace the credentials go to
		// +ui:label=Kind
		kind: *"ClusterSecretStore" | "SecretStore"
		// +usage=How often External Secrets reads the store again, as a duration such as 1h or 15m. A rotated credential reaches the addon's Secret at the next read
		// +ui:label=Refresh Interval
		refreshInterval: *"1h" | =~"^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$"
	}
}
	// --- end shared secret source parameters ---
	if secretSource == "external-secrets" {
		// +usage=Where the static unseal key lives in the store: 64 hex characters. External Secrets keeps it in the Secret unsealSecret names, beside the server, in place of the copy from vela-system
		// +ui:label=Unseal Key in the Store
		unsealKey: {
			// +usage=The store's key holding it
			// +ui:label=Key
			// +ui:placeholder=openbao/unseal
			key: =~"."
			// +usage=The property within it holding the key, for a structured secret
			// +ui:label=Property
			property?: =~"."
		}
	}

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
