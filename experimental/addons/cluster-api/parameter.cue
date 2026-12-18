parameter: {
	// +usage=cluster-api-operator chart version: exact, such as 0.30.1, or a range within its 0.30 minor, such as ~0.30.0, which upgrades the operator whenever a newer chart in it is published, hence the exact default. 0.30.0 or later, the first to run Cluster API 1.14
	// +ui:label=Cluster API Operator Chart Version
	// +ui:placeholder=0.30.1
	// +ui:optionsFrom=chart:https://kubernetes-sigs.github.io/cluster-api-operator/cluster-api-operator
	version: *"0.30.1" | string
	// +usage=Cluster API version for the core, kubeadm and Docker providers, such as v1.14.5: a v1.14 release, the line this operator runs. Cluster API supports no downgrade, and moves a minor at a time. Default: v1.14.5
	// +ui:label=Cluster API Version
	// +ui:placeholder=v1.14.5
	capiVersion: *"v1.14.5" | =~"^v[0-9]+\\.[0-9]+\\.[0-9]+$"
	// +usage=The providers that turn a machine into a node and run each cluster's control plane
	// +ui:label=Bootstrap and Control Plane
	bootstrap: {
		// +usage=The kubeadm bootstrap and control plane providers, at the Cluster API version: what the Docker, AWS, Azure and Google Cloud quick starts build on. Default: on
		// +ui:label=kubeadm
		kubeadm: *true | bool
		// +usage=The k3s bootstrap and control plane providers (cluster-api-k3s), for light clusters such as at the edge. A community provider on Cluster API's older v1beta1 contract
		// +ui:label=k3s
		k3s: {
			// +usage=Install the k3s providers
			// +ui:label=Enabled
			enabled: *false | bool
			// +usage=cluster-api-k3s release. Default: v0.5.1
			// +ui:label=Version
			// +ui:placeholder=v0.5.1
			version: *"v0.5.1" | =~"^v[0-9]+\\.[0-9]+\\.[0-9]+$"
		}
	}
	// +usage=The providers that make machines and networks, each in its own namespace. Credentials are never parameters: each cloud provider reads a Secret you make in vela-system, named here
	// +ui:label=Infrastructure
	infrastructure: {
		// +usage=The Docker provider (CAPD), at the Cluster API version: each node a container on the host's Docker, for development and tests only. Its controller runs privileged with the host's Docker socket, so it is root on the host: never on a shared or production cluster
		// +ui:label=Docker (development only)
		docker: *false | bool
		// +usage=The AWS provider (CAPA)
		// +ui:label=AWS
		aws: {
			// +usage=Install the AWS provider
			// +ui:label=Enabled
			enabled: *false | bool
			// +usage=CAPA release. Default: v2.13.1
			// +ui:label=Version
			// +ui:placeholder=v2.13.1
			version: *"v2.13.1" | =~"^v[0-9]+\\.[0-9]+\\.[0-9]+$"
			// +usage=Secret in vela-system holding the provider's settings, read when it installs: AWS_B64ENCODED_CREDENTIALS, from clusterawsadm bootstrap credentials encode-as-profile. Unset: the controller starts with no credentials, for AWSClusterControllerIdentity with IRSA or a role to assume
			// +ui:label=Settings Secret
			// +ui:placeholder=capa-credentials
			configSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}
		// +usage=The Azure provider (CAPZ), with the Azure Service Operator it bundles
		// +ui:label=Azure
		azure: {
			// +usage=Install the Azure provider
			// +ui:label=Enabled
			enabled: *false | bool
			// +usage=CAPZ release. Default: v1.28.1
			// +ui:label=Version
			// +ui:placeholder=v1.28.1
			version: *"v1.28.1" | =~"^v[0-9]+\\.[0-9]+\\.[0-9]+$"
			// +usage=Secret in vela-system holding the provider's settings, read when it installs, such as AZURE_SUBSCRIPTION_ID_B64. Unset: the provider's defaults; clusters authenticate through an AzureClusterIdentity, ideally workload identity
			// +ui:label=Settings Secret
			// +ui:placeholder=capz-settings
			configSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}
		// +usage=The Google Cloud provider (CAPG)
		// +ui:label=Google Cloud
		gcp: {
			// +usage=Install the Google Cloud provider
			// +ui:label=Enabled
			enabled: *false | bool
			// +usage=CAPG release. Default: v1.13.1
			// +ui:label=Version
			// +ui:placeholder=v1.13.1
			version: *"v1.13.1" | =~"^v[0-9]+\\.[0-9]+\\.[0-9]+$"
			// +usage=Secret in vela-system holding the provider's settings, read when it installs: GCP_B64ENCODED_CREDENTIALS, a service account key in base64
			// +ui:label=Settings Secret
			// +ui:placeholder=capg-credentials
			configSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}
	}
	// +usage=More providers, such as vSphere, Metal3 or OpenStack, each by its clusterctl name, or from a URL for one clusterctl doesn't know
	// +ui:advanced
	// +ui:label=More Providers
	// +ui:rowKey=name
	extraProviders?: [...{
		// +usage=What the provider does
		// +ui:label=Type
		// +ui:optionLabel=infrastructure:Infrastructure
		// +ui:optionLabel=bootstrap:Bootstrap
		// +ui:optionLabel=controlPlane:Control Plane
		// +ui:optionLabel=addon:Addon
		// +ui:optionLabel=ipam:IPAM
		// +ui:optionLabel=runtimeExtension:Runtime Extension
		type: *"infrastructure" | "bootstrap" | "controlPlane" | "addon" | "ipam" | "runtimeExtension"
		// +usage=The provider's name, as clusterctl knows it, such as vsphere, metal3 or openstack
		// +ui:label=Name
		// +ui:placeholder=vsphere
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The provider's release, such as v1.15.0
		// +ui:label=Version
		// +ui:placeholder=v1.15.0
		version: =~"^v[0-9]+\\.[0-9]+\\.[0-9]+$"
		// +usage=Namespace the provider runs in. Default: its name, then -system
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Where to fetch the provider's components, for one clusterctl doesn't know: the components file in its GitHub release, such as https://github.com/owner/repository/releases/v1.0.0/infrastructure-components.yaml
		// +ui:label=Fetch URL
		// +ui:placeholder=https://github.com/owner/repository/releases/v1.0.0/infrastructure-components.yaml
		fetchURL?: =~"^https://"
		// +usage=Secret in vela-system holding the provider's settings, read when it installs
		// +ui:label=Settings Secret
		configSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
	}]
	// +usage=Cluster API feature gates for the core provider, on or off by name, such as MachinePool or InPlaceUpdates. ClusterTopology is always on: the cluster definition is built on ClusterClass
	// +ui:advanced
	// +ui:label=Feature Gates
	// +ui:type=SwitchMap
	featureGates?: [string]: bool
	// +usage=Secret in vela-system with a GITHUB_TOKEN key, which the operator fetches providers from GitHub with: an unauthenticated address may fetch 60 times an hour, which hubs behind one address can use up. A provider with a settings Secret of its own reads that one instead, so put GITHUB_TOKEN in it too
	// +ui:advanced
	// +ui:label=GitHub Token Secret
	// +ui:placeholder=capi-github-token
	githubTokenSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
	// +usage=Where each provider's components are fetched from in place of GitHub, by provider name (cluster-api, kubeadm, docker, aws, azure, gcp, k3s, or a name in More Providers), for clusters that can't reach GitHub: a releases URL in GitHub's layout, or an OCI artifact
	// +ui:advanced
	// +ui:label=Provider Mirrors
	providerMirrors?: [string]: {
		// +usage=A releases URL in GitHub's layout, such as https://mirror.example.com/cluster-api/releases
		// +ui:label=URL
		url?: =~"^https?://"
		// +usage=An OCI artifact holding the components, such as registry.example.com/capi/core:v1.14.5
		// +ui:label=OCI
		oci?: string
	}
	// +usage=Leave the providers, the operator and their namespaces when the addon is disabled, so a Cluster made by hand keeps its controllers and its machines are never stranded. Set true to remove them all, providers first: any Cluster left then has no controller, its finalizers never clear, and on a cloud its machines keep running and billing. The CRDs are left either way
	// +ui:advanced
	// +ui:label=Remove Providers On Disable
	removeProvidersOnDisable: *false | bool
	// +usage=Replicas of the operator and of each provider's controller. One leads and the rest stand by. Default: 1
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=CPU and memory for the operator and for each provider's controller. Default: the chart's for the operator (100m and 100Mi requested, 300Mi at most), each provider's own for theirs
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What each is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=128Mi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most each may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=500m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=512Mi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the operator and every provider's controller only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the operator and every provider's controller tolerate. Default: the chart's, tolerating the control plane's taints, for the operator; none for the providers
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
	// +usage=Kubernetes affinity rules for the operator and every provider's controller, as in a pod spec. Default: the chart's, Linux nodes on amd64, arm64 or ppc64le, for the operator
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
	// +usage=Registry to pull the operator's and every provider's controller image from, in place of registry.k8s.io, gcr.io and ghcr.io, such as a mirror. Each image keeps its path under it. Azure's bundled Service Operator keeps its own
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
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
	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: cluster-api
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations and guards, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
