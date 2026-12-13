parameter: {
	// +usage=Linkerd version, as the edge chart version (2026.12.3 is edge-26.12.3): an exact release, or a range within one year, such as ~2026.12.0, which moves Linkerd on whenever a newer edge release in it is published (hence the exact default). Linkerd's open source project publishes edge releases only, roughly weekly; see https://linkerd.io/releases. Every chart the addon installs takes this version. From 2026.6.3, the edge Linkerd 2.20 was built from
	// +ui:label=Linkerd Chart Version
	// +ui:optionsFrom=chart:https://helm.linkerd.io/edge/linkerd-control-plane
	// +ui:docs=https://linkerd.io/releases/
	version: *"2026.12.3" | string
	// +usage=Secret in vela-system holding the mesh's trust anchor, the root every proxy's identity chains to, as tls.crt and tls.key. Made by hand ahead of enabling, it is copied into the linkerd namespace: give the same root to every cluster whose meshes must trust each other, or the existing root to take over a running Linkerd. Without it, one is generated on each cluster (ECDSA P-256, valid 10 years). Either way the copy in linkerd is kept when the addon is disabled and never written again, so a re-enable carries on with the same root
	// +ui:advanced
	// +ui:section=Trust
	// +ui:label=Trust Anchor Secret
	// +ui:placeholder=linkerd-trust-anchor
	// +ui:showWhen=secretSource == "config"
	trustAnchorSecret: *"linkerd-trust-anchor" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	// +usage=What a meshed pod accepts on a port no authorization covers. all-unauthenticated: anything (Linkerd's default). all-authenticated: meshed callers only. cluster-unauthenticated and cluster-authenticated: the same, from the cluster's own networks only. deny: nothing, so every port needs an authorization. audit: anything, logging what deny would refuse. The mesh trait sets it per workload
	// +ui:label=Default Inbound Policy
	// +ui:optionLabel=all-unauthenticated:All, Unauthenticated
	// +ui:optionLabel=all-authenticated:All, Meshed Only
	// +ui:optionLabel=cluster-unauthenticated:Cluster, Unauthenticated
	// +ui:optionLabel=cluster-authenticated:Cluster, Meshed Only
	// +ui:optionLabel=deny:Deny
	// +ui:optionLabel=audit:Audit
	defaultInboundPolicy: *"all-unauthenticated" | "all-authenticated" | "cluster-unauthenticated" | "cluster-authenticated" | "deny" | "audit"
	// +usage=Install the Linkerd CNI plugin, which sets up each meshed pod's traffic redirection from the node, so pods need no init container with NET_ADMIN. For clusters that refuse privileged pods in app namespaces, such as OpenShift or a namespace with the restricted Pod Security level
	// +ui:advanced
	// +ui:label=CNI Plugin
	cni: *false | bool
	// +usage=PodMonitors for the control plane and every meshed pod's proxy, which the prometheus addon picks up in every namespace. Needs the Prometheus operator's CRDs
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Replicas of each control plane Deployment: destination, identity and the proxy injector
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=Linkerd's high availability settings: a PodDisruptionBudget per controller, required anti-affinity so no two replicas share a node (so it needs a node per replica, and a replica with no node to go to stays Pending), and the injector's webhook failing closed, so no pod starts in a meshed namespace while the injector is down. Needs replicas of 2 or more
	// +ui:label=High Availability
	highAvailability: *false | bool
	// +usage=Keep Linkerd's CRDs when the addon is disabled, and with them every Server, authorization and route policy in the cluster. false deletes the CRDs and all of those on disable
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool
	// +usage=Clusters to run Linkerd on. Leave empty for every cluster: each runs a mesh of its own, with its own trust anchor unless the same one is in vela-system there
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=CPU and memory for each control plane container: destination, identity, the proxy injector, the policy controller and the heartbeat. Default: none set
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Control Plane Resources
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
	// +usage=CPU and memory for every proxy Linkerd injects, the control plane's included. The mesh trait sets them per workload. Default: none set
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Proxy Resources
	proxyResources?: {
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
	// +usage=Run the control plane only on nodes with these labels, beside the chart's kubernetes.io/os: linux. The CNI plugin runs on every node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the control plane tolerates, so it can run on nodes kept for it. The CNI plugin tolerates every taint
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
		// +usage=Nodes the control plane may run on, as a pod spec's node affinity. The chart takes no pod affinity: highAvailability spreads the replicas
	// +ui:advanced
	// +ui:section=Pods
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
	// +usage=PriorityClass for the control plane and the CNI plugin. Default: none
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry and path to pull Linkerd's images from instead of cr.l5d.io/linkerd, such as a mirror. Each image keeps its name under it: controller, proxy, debug and cni-plugin
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com/linkerd
	imageRegistry?: string
	// +usage=Secrets holding the credentials to pull Linkerd's images, in each namespace Linkerd runs in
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
		// +usage=Where the trust anchor's certificate and private key are in the store, each as PEM. External Secrets keeps them in linkerd/linkerd-trust-anchor on every cluster, so every cluster's mesh shares the root
		// +ui:section=Credentials
		// +ui:label=Trust Anchor
		trustAnchor: {
			// +usage=The root certificate, as PEM
			// +ui:label=Certificate
			certificate: {
				// +usage=The store's key
				// +ui:label=Key
				// +ui:placeholder=linkerd/trust-anchor
				key: =~"."
				// +usage=The property within it, for a structured secret
				// +ui:label=Property
				property?: =~"."
				// +usage=The version to read, where the store keeps versions. Default: the newest
				// +ui:label=Version
				version?: =~"."
			}
			// +usage=The root's private key, as PEM
			// +ui:label=Private Key
			privateKey: {
				// +usage=The store's key
				// +ui:label=Key
				// +ui:placeholder=linkerd/trust-anchor
				key: =~"."
				// +usage=The property within it, for a structured secret
				// +ui:label=Property
				property?: =~"."
				// +usage=The version to read, where the store keeps versions. Default: the newest
				// +ui:label=Version
				version?: =~"."
			}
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
