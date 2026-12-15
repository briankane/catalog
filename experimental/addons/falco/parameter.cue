parameter: {
	// +usage=Falco Operator chart version, exact, at 0.4.0 or later. A range is refused, since the CRDs Job applies one release's CRDs. The operator is young (its API is v1alpha1) and each 0.x minor can change it, so upgrade one minor at a time
	// +ui:label=Falco Operator Chart Version
	// +ui:placeholder=0.4.0
	// +ui:optionsFrom=chart:https://falcosecurity.github.io/charts/falco-operator
	version: *"0.4.0" | string
	// +usage=Where the CRDs Job downloads the operator's CRDs, as this URL, then falco-operator- and the chart version, then /charts/falco-operator/crds/. Default: the falcosecurity/charts repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/falcosecurity/charts
	crdsURL: *"https://raw.githubusercontent.com/falcosecurity/charts" | =~"^https?://"
	// +usage=Namespace the operator, Falco and Falcosidekick run in, and where the rules definitions write their Rulesfiles. Default: falco
	// +ui:label=Namespace
	// +ui:placeholder=falco
	namespace: *"falco" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster, each watched by a Falco of its own
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Falco version the operator runs, such as 0.45.2. Default: the one the operator release pins, 0.45.2 on chart 0.4.0
	// +ui:advanced
	// +ui:label=Falco Version
	// +ui:placeholder=0.45.2
	falcoVersion?: =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=Falco's own rule sets to load. stable is the maintained set every install starts with; incubating and sandbox add newer rules that fire far more often, so turn them on to try them, not by default
	// +ui:label=Default Rules
	// +ui:type=SwitchMap
	defaultRules: {
		// +usage=The stable rules, falco-rules
		// +ui:label=Stable
		stable: *true | bool
		// +usage=The incubating rules, falco-incubating-rules
		// +ui:label=Incubating
		incubating: *false | bool
		// +usage=The sandbox rules, falco-sandbox-rules
		// +ui:label=Sandbox
		sandbox: *false | bool
	}
	// +usage=The tag of each rule set loaded from ghcr.io. A major tag such as 5 follows that line's fixes; a full one such as 5.2.0 holds it still. The three sets are versioned apart
	// +ui:advanced
	// +ui:label=Rules Versions
	rulesVersions: {
		// +usage=Tag of falco-rules. Default: 5
		// +ui:label=Stable
		// +ui:placeholder=5
		stable: *"5" | =~"^[0-9]+(\\.[0-9]+){0,2}$"
		// +usage=Tag of falco-incubating-rules. Default: 6
		// +ui:label=Incubating
		// +ui:placeholder=6
		incubating: *"6" | =~"^[0-9]+(\\.[0-9]+){0,2}$"
		// +usage=Tag of falco-sandbox-rules. Default: 6
		// +ui:label=Sandbox
		// +ui:placeholder=6
		sandbox: *"6" | =~"^[0-9]+(\\.[0-9]+){0,2}$"
	}
	// +usage=The least priority a rule needs for Falco to raise its alert. Default: debug, so every loaded rule can fire
	// +ui:label=Minimum Priority
	minPriority: *"debug" | "informational" | "notice" | "warning" | "error" | "critical" | "alert" | "emergency"
	// +usage=Falcosidekick, which counts each alert for Prometheus and sends it on to Alertmanager, Loki, chat and other outputs. Falco writes every alert to its log either way
	// +ui:label=Alerts
	alerts: {
		// +usage=Run Falcosidekick and have Falco send it every alert
		// +ui:label=Enabled
		enabled: *true | bool
		// +usage=The least priority Falcosidekick sends on to its outputs. Default: debug, every alert Falco raises
		// +ui:label=Minimum Priority
		minPriority?: "debug" | "informational" | "notice" | "warning" | "error" | "critical" | "alert" | "emergency"
		// +usage=Alertmanager to send each alert to, such as the prometheus addon's
		// +ui:label=Alertmanager URL
		// +ui:placeholder=http://prometheus-alertmanager.monitoring:9093
		// +ui:requiresAddon=prometheus
		alertmanagerURL?: =~"^https?://[^\\s]+$"
		// +usage=Loki to push each alert to, such as the loki addon's. Not needed where vector ships the cluster's logs, as Falco writes every alert to its own
		// +ui:label=Loki URL
		// +ui:placeholder=http://loki.o11y-system:3100
		// +ui:requiresAddon=loki
		lokiURL?: =~"^https?://[^\\s]+$"
		// +usage=A Secret in the addon's namespace whose keys Falcosidekick reads as settings, for outputs that need credentials: SLACK_WEBHOOKURL, PAGERDUTY_ROUTINGKEY and the like. Make it by hand, by GitOps or with external-secrets; the addon only names it
		// +ui:label=Outputs Secret
		// +ui:placeholder=falcosidekick-outputs
		secret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	}
	// +usage=Falcosidekick UI, a web page listing recent alerts, behind a login. It runs a Redis to keep them. Needs alerts
	// +ui:label=UI
	ui: {
		// +usage=Run the UI
		// +ui:label=Enabled
		enabled: *false | bool
		// +usage=How long the UI keeps each alert, such as 7d or 12h. Default: for good, until Redis's volume fills
		// +ui:label=Keep Alerts For
		// +ui:placeholder=7d
		ttl?: =~"^[0-9]+[smhdw]$"
		// +usage=The Secret in vela-system the UI's login is copied from, key FALCOSIDEKICK_UI_USER as user:password. Made before or after enabling, by hand or with vela config create. Without one, the addon generates a login for user admin, read with kubectl get secret falcosidekick-ui-login -n falco
		// +ui:label=Login Secret
		// +ui:placeholder=falcosidekick-ui-login
		loginSecret: *"falcosidekick-ui-login" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	}
	// +usage=Have the prometheus addon scrape Falco and Falcosidekick: a PodMonitor for Falco's metrics, and Falcosidekick's ServiceMonitor and alert rules. The runtime-check step reads the counts it scrapes
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Falcosidekick's Grafana dashboards, as ConfigMaps the grafana addon loads
	// +ui:label=Dashboards
	// +ui:requiresAddon=grafana
	dashboards: *false | bool
	// +usage=Run Falco's artifact sidecar unconfined by AppArmor. On nodes whose runtime applies its default AppArmor profile (Ubuntu, GKE's COS) the sidecar can't signal Falco, so new rules are written but never loaded, while everything looks healthy. Falco itself already runs privileged and unconfined. Nodes without AppArmor ignore it. Changing it restarts the Falco pods
	// +ui:advanced
	// +ui:label=AppArmor Unconfined Sidecar
	appArmorUnconfined: *true | bool
	// +usage=More falco.yaml settings, applied over the addon's own, such as engine.kind kmod for an older kernel, or buffer sizes. Written as a Config the operator merges in
	// +ui:advanced
	// +ui:label=Falco Config
	// +ui:type=YAML
	falcoConfig?: {...}
	// +usage=CPU and memory for each Falco pod. Default: the operator's, 100m and 512Mi requested, 1 core and 1Gi at most
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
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
	// +usage=Run Falco only on nodes with these labels. Falco watches only the nodes it runs on, so leave it empty to watch every node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints Falco tolerates, so it watches nodes kept for other work too. Default: the control plane taint, node-role.kubernetes.io/control-plane NoSchedule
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
	// +usage=Kubernetes affinity rules for the Falco pods, as in a pod spec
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
	// +usage=PriorityClass for the Falco pods, such as system-node-critical, so they are the last evicted from a busy node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull every image from instead of docker.io, such as a mirror: the operator, Falco, the artifact sidecar, Falcosidekick and its UI. Each keeps its path under it, such as falcosecurity/falco. Rules and plugins still come from ghcr.io
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in the addon's namespace holding the credentials to pull the images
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
		// +usage=Where the UI's login lives in the store, as user:password. External Secrets keeps it in the login Secret in the addon's namespace, in place of the copy from vela-system
		// +ui:section=Credentials
		// +ui:label=UI Login
		uiLogin?: {
			// +usage=The store's key holding it
			// +ui:label=Key
			key: =~"."
			// +usage=The property within the key, for a structured secret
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
