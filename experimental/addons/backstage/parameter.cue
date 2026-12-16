parameter: {
	// +usage=Backstage chart version: exact, or a range within major 2 at 2.10.0 or later, such as ~2.13.0. A range upgrades the chart whenever a newer one in it is published, hence the exact default. The chart doesn't pick the Backstage version: image does
	// +ui:label=Backstage Chart Version
	// +ui:optionsFrom=chart:https://backstage.github.io/charts/backstage
	version: *"2.13.0" | string
	// +usage=The Backstage image. Default: upstream's stock image, built from create-app as is, which is for evaluating Backstage: it can't take plugins of its own. A team's own image, built with create-app and its plugins, goes here, and everything the addon wires in (config, database, catalog, Kubernetes) works with it
	// +ui:label=Image
	// +ui:placeholder=registry.example.com/platform/backstage:1.4.2
	image: *"ghcr.io/backstage/backstage:1.55.2@sha256:68f2025a3f2774e04d58a65a948ccd04a93ddab7b7977be850e9df6d3beae6e3" | string
	// +usage=Namespace to install Backstage into, where its credentials Secret and database live too. The connector stays in vela-system
	// +ui:label=Namespace
	namespace: *"backstage" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=The address people open Backstage at, such as https://backstage.example.com. Backstage only answers at the address it is told, so set it to how browsers reach it. Default: https:// and the gateway's host, the ingress's host (http:// without tlsSecret), else http://localhost:7007 for a port-forward
	// +ui:label=URL
	// +ui:placeholder=https://backstage.example.com
	url?: =~"^https?://[^\\s/]+(/[^\\s]*)?$"
	// +usage=Expose Backstage through a Gateway API route. Needs a Gateway API implementation, such as the envoy-gateway or traefik addon
	// +ui:label=Gateway
	gateway?: {
		// +usage=The host Backstage answers at
		// +ui:label=Host
		// +ui:placeholder=backstage.example.com
		host: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The Gateway the route attaches to
		// +ui:label=Gateway
		parentRef: {
			// +usage=The Gateway's name
			// +ui:label=Name
			// +ui:placeholder=public
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The Gateway's namespace, which has to allow routes from Backstage's. Default: Backstage's namespace
			// +ui:label=Namespace
			namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The Gateway listener to attach to, by name. Default: every listener that takes the route
			// +ui:label=Listener
			sectionName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
	}
	// +usage=Expose Backstage through an Ingress, for a cluster without a Gateway API implementation
	// +ui:label=Ingress
	ingress?: {
		// +usage=The host Backstage answers at
		// +ui:label=Host
		// +ui:placeholder=backstage.example.com
		host: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The IngressClass. Default: the cluster's default class
		// +ui:label=Class Name
		className?: string
		// +usage=A TLS Secret in Backstage's namespace for the host. Unset: plain HTTP
		// +ui:label=TLS Secret
		tlsSecret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	}
	// +usage=Backstage's Service type. With pluginOnly or chartInstall false, the connector's instead, for a Backstage that runs elsewhere
	// +ui:label=Service Type
	serviceType: *"ClusterIP" | "NodePort" | "LoadBalancer"
	// +usage=Where Backstage keeps its catalog and the rest of its state. memory: in the pod, gone on a restart; the catalog fills again from the connector and the files within minutes, but software template runs and anything registered by hand are lost, so it is for trying Backstage out. cloudnativePG: a Postgres cluster the addon makes beside Backstage, through the cloudnative-pg addon, which comes in as a dependency. external: a Postgres you run. Either Postgres keeps each plugin in a schema of its own in one database, so the user needs no right to create databases
	// +ui:label=Database
	// +ui:optionLabel=memory:In Memory
	// +ui:optionLabel=cloudnativePG:CloudNativePG
	// +ui:optionLabel=external:External Postgres
	database: *"memory" | "cloudnativePG" | "external"
	if database == "cloudnativePG" {
		// +usage=The Postgres cluster the addon makes in Backstage's namespace. Backstage reads its credentials from the Secret CloudNativePG keeps. Disabling the addon deletes the cluster and its data: for data you keep, make the cluster in an Application of your own and use external
		// +ui:label=CloudNativePG
		// +ui:requiresAddon=cloudnative-pg
		cloudnativePG: {
			// +usage=The cluster's name; its credentials are in the Secret of that name with -app after it
			// +ui:label=Cluster Name
			cluster: *"backstage-db" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Postgres instances: one primary, the rest replicas that take over if it fails
			// +ui:label=Instances
			instances: *1 | int & >=1 & <=5
			// +usage=Size of each instance's volume
			// +ui:label=Storage
			// +ui:type=Memory
			storage: *"5Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	if database == "external" {
		// +usage=The Postgres you run. A CloudNativePG cluster of your own fits: host is its name with -rw after it, secret its name with -app after it
		// +ui:label=External Postgres
		external: {
			// +usage=The server's host name. Needed
			// +ui:label=Host
			// +ui:placeholder=postgres.db.svc
			host?: =~"^[^\\s]+$"
			// +usage=The server's port
			// +ui:label=Port
			port: *5432 | int & >=1 & <=65535
			// +usage=The database Backstage uses, which must exist
			// +ui:label=Database
			database: *"backstage" | =~"^[^\\s]+$"
			// +usage=A Secret in Backstage's namespace holding the user and password. Needed
			// +ui:label=Secret
			secret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			// +usage=The Secret's key holding the user name
			// +ui:label=Username Key
			usernameKey: *"username" | string
			// +usage=The Secret's key holding the password
			// +ui:label=Password Key
			passwordKey: *"password" | string
		}
	}
	// +usage=Run the connector, which lists the cluster's Applications as Backstage entities (each Application a System, each component a Component) for Backstage to read as catalog YAML. Off for a Backstage that gets its Applications another way
	// +ui:label=Connector
	connector: *true | bool
	// +usage=VelaUX's address, such as https://velaux.example.com, for a link from each entity to its Application there, and from the software template's output to the new Application. With catalog.source velaux, VelaUX's own public URL wins where it has one
	// +ui:label=VelaUX URL
	// +ui:placeholder=https://velaux.example.com
	velauxURL?: =~"^https?://[^\\s/]+(/[^\\s]*)?$"
	// +usage=Where the catalog's Applications come from
	// +ui:label=Catalog
	catalog: {
		// +usage=connector: the connector lists this cluster's Applications itself. velaux: the connector reads them from VelaUX with a service key, a plain VelaUX's own or every hub joined to a Global Portal, named after their hub
		// +ui:label=Source
		// +ui:optionLabel=connector:This Cluster
		// +ui:optionLabel=velaux:VelaUX
		source: *"connector" | "velaux"
		// +usage=The VelaUX the connector reads, with source velaux
		// +ui:label=VelaUX
		velaux?: {
			// +usage=VelaUX's or the Global Portal's address as the connector reaches it. Needed
			// +ui:label=URL
			// +ui:placeholder=https://velaux-portal-server.vela-system.svc:8443
			url?: =~"^https?://[^\\s/]+(/[^\\s]*)?$"
			// +usage=A Secret in vela-system holding the service key under key, and VelaUX's CA under ca.crt where it is not publicly trusted. The connector reads it through the API, again at most once a minute, so it may be made after the addon and rotated without a restart
			// +ui:label=Key Secret
			keySecret: *"backstage-velaux-key" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		}
	}
	// +usage=List the Applications in vela-system too, the addons' own among them. Off, the catalog holds your teams' Applications only. 1.2.0 listed them
	// +ui:advanced
	// +ui:label=System Applications
	systemApplications: *false | bool
	// +usage=Show each component's workloads (pods, Deployments, restarts, events and logs) in the Kubernetes tab of its page, with read access to workload kinds on this cluster, never Secrets or ConfigMaps
	// +ui:label=Kubernetes Tab
	kubernetes: *true | bool
	// +usage=The name of the cluster Backstage runs on, for the Kubernetes tab. On a Global Portal's catalog, name it after the hub this cluster is, as each entity names its hub's cluster
	// +ui:advanced
	// +ui:label=Local Cluster Name
	kubernetesLocalName: *"local" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Other clusters the Kubernetes tab reads, each named after its hub, so an entity from a Global Portal shows its workloads from its own hub
	// +ui:advanced
	// +ui:label=Other Clusters
	kubernetesClusters: *[] | [...{
		// +usage=The hub's name, as the entities name it
		// +ui:label=Name
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The cluster's API server address
		// +ui:label=URL
		// +ui:placeholder=https://us.example.com:6443
		url: =~"^https://[^\\s/]+(/[^\\s]*)?$"
		// +usage=A Secret in Backstage's namespace holding the token under token and the cluster's CA under ca.crt, such as a copy of a ServiceAccount token Secret made on that cluster
		// +ui:label=Secret
		secret: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	}]
	// +usage=Software templates in Backstage, which write a new Application from a form and publish it to GitHub when given a repository: the shipped one or VelaUX's, as templates.source says. Off, none
	// +ui:label=Software Template
	softwareTemplates: *true | bool
	// +usage=Where Backstage's software templates come from. shipped: the one KubeVela Application template the addon ships. velaux: one per component type below, drawn from the definition's own parameters and form hints, and a set per hub on a Global Portal. velaux needs catalog.source velaux and a service key holding schema-reader
	// +ui:label=Software Templates
	templates: {
		// +usage=shipped: the addon's own template. velaux: a template per component type, from VelaUX's definitions
		// +ui:label=Source
		// +ui:optionLabel=shipped:Shipped Template
		// +ui:optionLabel=velaux:From VelaUX's Definitions
		source: *"shipped" | "velaux"
		// +usage=Component types that get a template, with source velaux; "*" for every one VelaUX offers
		// +ui:label=Components
		components: *["webservice", "worker", "task", "cron-task", "daemon", "statefulset"] | [...(=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" | "*")]
		// +usage=Traits offered on each template's Traits page, with source velaux; "*" for every one that applies
		// +ui:label=Traits
		traits: *["scaler", "gateway", "resource", "env", "labels", "annotations", "storage", "hpa", "backstage"] | [...(=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" | "*")]
	}
	// +usage=Let anyone who reaches Backstage sign in as a guest, with the stock image's allow-all permissions. Fine behind a port-forward; turn it off once your own image signs people in through your identity provider
	// +ui:label=Guest Sign In
	guestSignIn: *true | bool
	// +usage=A Secret in Backstage's namespace holding credentials as environment variables, one per key in credentialKeys, such as GITHUB_TOKEN for publishing to GitHub. Every key is optional, so Backstage starts without it: kubectl create secret generic backstage-credentials -n backstage --from-literal=GITHUB_TOKEN=...
	// +ui:section=Credentials
	// +ui:label=Credentials Secret
	credentialsSecret: *"backstage-credentials" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	// +usage=The keys read from credentialsSecret, each into the variable of that name, which app-config reads as ${NAME}. Default: GITHUB_TOKEN, which the stock image's GitHub integration reads
	// +ui:advanced
	// +ui:section=Credentials
	// +ui:label=Credential Keys
	credentialKeys: *["GITHUB_TOKEN"] | [...=~"^[A-Za-z_][A-Za-z0-9_]*$"]
	// +usage=Backstage app-config of your own, such as organization.name or a sign-in provider, loaded last so it wins over the addon's. Never put a secret here: reference a variable from credentialsSecret as ${NAME}
	// +ui:advanced
	// +ui:type=YAML
	// +ui:label=App Config
	appConfig?: {...}
	// +usage=Hosts Backstage may read catalog files from, besides the connector: those of backstage-location targets and any url Location in appConfig
	// +ui:advanced
	// +ui:label=Allowed Hosts
	allowedHosts: *["raw.githubusercontent.com"] | [...=~"^[^\\s/]+$"]
	// +usage=The image's own app-config files, loaded first, before the addon's and appConfig. Default: create-app's app-config.yaml. Its app-config.production.yaml sets backend.listen as a string, which clashes with the port the chart sets, so leave it out
	// +ui:advanced
	// +ui:label=Image Config Files
	imageConfigFiles: *["app-config.yaml"] | [...=~"^[^\\s]+$"]
	// +usage=Backstage replicas. More than one needs a Postgres database
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Keep Backstage available through node drains, with a PodDisruptionBudget. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=CPU and memory for each Backstage pod. Default: requests of 100m CPU and 512Mi memory, and a 1Gi memory limit
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:type=CPU
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			// +ui:label=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:type=CPU
			// +ui:label=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			// +ui:label=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=CPU and memory for the connector. Default: requests of 10m CPU and 32Mi memory, limits of 200m and 64Mi
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Connector Resources
	connectorResources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:type=CPU
			// +ui:label=CPU
			cpu: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			// +ui:label=Memory
			memory: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:type=CPU
			// +ui:label=CPU
			cpu: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:type=Memory
			// +ui:label=Memory
			memory: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run Backstage and the connector only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints Backstage and the connector tolerate, so they can run on nodes kept for them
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
	// +usage=Kubernetes affinity rules for Backstage's and the connector's pods, as in a pod spec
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
	// +usage=The PriorityClass for Backstage's and the connector's pods
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class Name
	priorityClassName?: string
	// +usage=Registry to pull Backstage's and the connector's images from instead of their own, such as a mirror. Each image keeps its path under it, backstage/backstage and kubevela/backstage-connector
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets holding the credentials to pull the images, in Backstage's namespace and in vela-system for the connector
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// +usage=The connector's image, built from the addon's connector/ directory
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Connector Image
	connectorImage: *"ghcr.io/kubevela/backstage-connector:v0.5.0" | string
	// +usage=Ignored since 2.0.0: Backstage and the connector run on the hub, where the Applications are
	// +ui:hidden
	clusters?: [...string]
	// +usage=Ignored since 2.0.0: the addon's Application is addon-backstage
	// +ui:hidden
	name?: string
	// +usage=The connector alone, as chartInstall false, with its Service of serviceType. Kept for 1.2.0: use chartInstall false
	// +ui:hidden
	pluginOnly: *false | bool
	// +usage=1.2.0's CPU for the connector, requests and limits both, when connectorResources is unset
	// +ui:hidden
	cpu?: number | string
	// +usage=1.2.0's memory for the connector, requests and limits both, when connectorResources is unset
	// +ui:hidden
	memory?: string
	// +usage=1.2.0's CPU and memory for Backstage, requests and limits both, when resources is unset
	// +ui:hidden
	backstageapp?: {
		// +usage=CPU, requests and limits both
		cpu?: number | string
		// +usage=Memory, requests and limits both
		memory?: string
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
