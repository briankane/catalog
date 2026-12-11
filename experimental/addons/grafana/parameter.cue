parameter: {
	// +usage=Grafana chart version: exact, or a range within one major, at 15.0.0 or later. Earlier charts sent the admin's credentials with every dashboard download a sidecar made. A range upgrades Grafana whenever a newer chart in it is published, hence the exact default. Grafana migrates its database forward only, so never lower it
	// +ui:label=Chart Version
	// +ui:placeholder=15.0.0
	// +ui:optionsFrom=chart:https://grafana-community.github.io/helm-charts/grafana
	version: *"15.0.0" | string
	// +usage=Namespace Grafana runs in. The vela-prism addon finds Grafana's admin Secret only in o11y-system
	// +ui:label=Namespace
	// +ui:placeholder=o11y-system
	namespace: *"o11y-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Deploy to the named clusters. Default: the hub alone, one Grafana for the platform. VelaUX links a Grafana on the hub, or the one url names
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=The address people open Grafana at, such as https://grafana.example.com: Grafana's root URL, and VelaUX's link to it. Default: the ingress or gateway host; else the LoadBalancer's or a node's address, read once the Service has one; else the in-cluster address
	// +ui:label=URL
	// +ui:placeholder=https://grafana.example.com
	url?: =~"^https?://[^/\\s]+(/[^\\s]*)?$"
	// +usage=How Grafana's Service is reached: ClusterIP, in the cluster alone (with port-forward, an ingress or a gateway), NodePort or LoadBalancer. It answers on port 3000 either way
	// +ui:label=Service Type
	serviceType: *"ClusterIP" | "NodePort" | "LoadBalancer"
	// +usage=An Ingress in front of Grafana
	// +ui:label=Ingress
	ingress?: {
		// +usage=The host it answers on
		// +ui:label=Host
		// +ui:placeholder=grafana.example.com
		host: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The IngressClass to use. Default: the cluster's default class
		// +ui:label=Class
		// +ui:placeholder=nginx
		className?: string
		// +usage=A Secret in the namespace holding the host's TLS certificate, which makes the root URL https
		// +ui:label=TLS Secret
		tlsSecret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	}
	// +usage=A Gateway API HTTPRoute in front of Grafana, on a Gateway you run
	// +ui:label=Gateway
	gateway?: {
		// +usage=The host it answers on
		// +ui:label=Host
		// +ui:placeholder=grafana.example.com
		host: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The Gateway to attach to
		// +ui:label=Gateway
		parentRef: {
			// +usage=The Gateway's name
			// +ui:label=Name
			// +ui:placeholder=public
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			// +usage=The Gateway's namespace. Default: Grafana's
			// +ui:label=Namespace
			namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The Gateway listener to attach to, by name. Default: every listener that allows it
			// +ui:label=Listener
			// +ui:placeholder=https
			sectionName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
	}
	// +usage=Size of a volume for Grafana's database, such as 5Gi. Without it, users, folders, API keys and anything made in Grafana's UI go when its pod restarts; dashboards and data sources from ConfigMaps and the grafana-operator definitions come back by themselves
	// +ui:label=Storage
	// +ui:type=Memory
	// +ui:placeholder=5Gi
	storage?: =~"^([1-9][0-9]{0,63})(E|P|T|G|M|K|Ei|Pi|Ti|Gi|Mi|Ki)$"
	// +usage=StorageClass for that volume. Default: the cluster's default class
	// +ui:advanced
	// +ui:label=Storage Class
	storageClassName?: string
	// +usage=Grafana plugins to install at start, by id, such as grafana-clock-panel; grafana-clock-panel@2.1.8 for a version
	// +ui:advanced
	// +ui:label=Plugins
	// +ui:placeholder=grafana-clock-panel
	plugins?: [...string]
	// +usage=Load dashboards and data sources from ConfigMaps labelled grafana_dashboard or grafana_datasource in every namespace, as the prometheus addon ships its own. A dashboard goes in the folder its grafana_folder annotation names
	// +ui:label=ConfigMap Discovery
	discovery: *true | bool
	// +usage=The KubeVela System dashboard, of vela-core and cluster-gateway, from the prometheus addon's Prometheus. Needs discovery, and vela-core's metrics with its ServiceMonitor on (core.metrics.serviceMonitor.enabled)
	// +ui:label=KubeVela Dashboard
	kubevelaDashboard: *true | bool
	// +usage=Install the grafana-operator addon and register this Grafana with it, so applications ship dashboards, data sources and folders as grafana-operator components
	// +ui:label=Definitions with grafana-operator
	operator: *true | bool
	// +usage=A ServiceMonitor for Grafana's own metrics. Needs the prometheus addon, or the Prometheus operator's CRDs
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=CPU and memory for Grafana. Default: none set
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
	// +usage=Run Grafana only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints Grafana tolerates, so it can run on nodes kept for it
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
	// +usage=Kubernetes affinity rules for Grafana, as in a pod spec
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
	// +usage=PriorityClass for Grafana
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=When to pull Grafana's images
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Policy
	imagePullPolicy: *"IfNotPresent" | "Never" | "Always"
	// +usage=Registry to pull Grafana's images from instead of docker.io and quay.io, such as a mirror. Each image keeps its path under it, such as grafana/grafana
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
	// +usage=Grafana's name to the vela-prism addon: its admin is the Secret grafana, a dot and this name (grafana.default by default), in the namespace, keys username and password. Make that Secret in vela-system before or after enabling, by hand (kubectl create secret generic grafana.default -n vela-system --from-literal=username=admin --from-literal=password=...), and the addon copies it in. With none, the addon generates an admin, admin with a random password: read it with kubectl get secret grafana.default -n o11y-system. One made in the namespace by hand is used as it is
	// +ui:advanced
	// +ui:section=Credentials
	// +ui:label=Grafana Name
	grafanaName: *"default" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Name of the Config in vela-system that VelaUX's Grafana link reads
	// +ui:advanced
	// +ui:label=VelaUX Config Name
	configName: *"grafana-vela" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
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
		// +usage=Where the admin's username and password live in the store. External Secrets keeps them in the admin Secret, grafana.default for the default grafanaName, in the namespace, in place of the copy from vela-system
		// +ui:section=Credentials
		// +ui:label=Admin Credentials
		adminCredentials: {
			// +usage=The store's key holding them
			// +ui:label=Key
			// +ui:placeholder=grafana/admin
			key: =~"."
			// +usage=The property within it holding the username
			// +ui:label=Username Property
			usernameProperty: *"username" | =~"."
			// +usage=The property within it holding the password
			// +ui:label=Password Property
			passwordProperty: *"password" | =~"."
		}
	}

	// Parameters of grafana 0.4.4, still read from an install that set them.

	// +usage=From grafana 0.4.4: false installs no Grafana. Use chartInstall
	// +ui:hidden
	install?: bool
	// +usage=From grafana 0.4.4: CPU for Grafana, requested and limited. Use resources
	// +ui:hidden
	cpu?: number | string
	// +usage=From grafana 0.4.4: memory for Grafana, requested and limited. Use resources
	// +ui:hidden
	memory?: string
	// +usage=From grafana 0.4.4, ignored: the Kubernetes API data source is gone
	// +ui:hidden
	kubeEndpoint?: string
	// +usage=From grafana 0.4.4, ignored: version picks Grafana, imageRegistry a mirror
	// +ui:hidden
	image?: string
	// +usage=From grafana 0.4.4, ignored: the admin is in the admin Secret grafanaName names
	// +ui:hidden
	adminUser?: string
	// +usage=From grafana 0.4.4, ignored: the admin is in the admin Secret grafanaName names
	// +ui:hidden
	adminPassword?: string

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
	// grafana 0.4.4's install, stored by an install that set it.
	if install != _|_ {chartInstall: install}

	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: grafana
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
		// +usage=Deletes grafana.grafana-vela, the copy of the admin's password 0.4.4's VelaUX Config left beside Grafana through vela-prism, which nothing reads. With another configName, delete its copy, grafana and a dot before the name, yourself. It runs unless switched off here
		// +ui:label=Clean Up 0.x
		"clean-up-0x": *true | bool
		// +usage=Deletes 0.4.4's Grafana Deployment, whose selector the chart changes, so the chart creates it again. Nothing is lost, as 0.4.4 kept Grafana's database on an emptyDir. It runs unless switched off here
		// +ui:label=Recreate 0.x
		"recreate-0x": *true | bool
		// +usage=When the admin's password is still kubevela, 0.4.4's published default, deletes the admin Secret so the addon generates a random password in its place, or copies the one made in vela-system. Grafana starts on a fresh database, so the new one applies. It runs unless switched off here
		// +ui:label=Rotate Default Password 0.x
		"rotate-default-password-0x": *true | bool
		// +usage=Stamps Helm's ownership on 0.4.4's Service and ServiceAccount, so the chart adopts them in place and Grafana keeps its address. It runs unless switched off here
		// +ui:label=Take Over 0.x
		"takeover-0x": *true | bool
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
