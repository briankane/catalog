parameter: {
	// +usage=Trivy Operator chart version, exact, at 0.25.0 or later. The chart is numbered apart from the operator: chart 0.N.p runs Trivy Operator 0.(N-2).p, so 0.39.0 is Trivy Operator 0.37.0, whose CRDs the addon applies. A range is refused on every installer, since the CRDs come from one release
	// +ui:label=Trivy Operator Chart Version
	// +ui:placeholder=0.39.0
	// +ui:optionsFrom=chart:https://aquasecurity.github.io/helm-charts/trivy-operator
	version: *"0.39.0" | string
	// +usage=Where the CRDs Job downloads the CRDs, as this URL, then /v and the operator version, then deploy/helm/crds/ and each file. Default: the trivy-operator repository on GitHub. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/aquasecurity/trivy-operator
	crdsURL: *"https://raw.githubusercontent.com/aquasecurity/trivy-operator" | =~"^https?://"
	// +usage=Namespace Trivy Operator runs in, where its scan Jobs run too. Default: trivy-system
	// +ui:label=Namespace
	// +ui:placeholder=trivy-system
	namespace: *"trivy-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Deploy to the named clusters. Leave empty to deploy to every cluster: each cluster's operator scans the workloads of its own cluster only
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Scan only the workloads in these namespaces. Default: every namespace
	// +ui:label=Target Namespaces
	// +ui:placeholder=shop
	targetNamespaces?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
	// +usage=Never scan the workloads in these namespaces, given by name or a glob such as kube-*. Only read while targetNamespaces is empty
	// +ui:label=Exclude Namespaces
	// +ui:placeholder=kube-*
	excludeNamespaces?: [...string]
	// +usage=What the operator checks. Each makes a kind of report: vulnerabilities in images, secrets baked into them, workload configuration, RBAC, node components, the compliance specs below, and software bills of materials. Turn configAudit off where Kyverno's Pod Security policies already cover it
	// +ui:label=Scanners
	// +ui:type=SwitchMap
	scanners: close({
		// +usage=Vulnerabilities in each container's image (VulnerabilityReports)
		// +ui:label=Vulnerabilities
		vulnerabilities: *true | bool
		// +usage=Secrets baked into each container's image (ExposedSecretReports)
		// +ui:label=Exposed Secrets
		exposedSecrets: *true | bool
		// +usage=Misconfigured workloads, Services, Ingresses and the like (ConfigAuditReports)
		// +ui:label=Config Audit
		configAudit: *true | bool
		// +usage=Roles and ClusterRoles that grant too much (RbacAssessmentReports)
		// +ui:label=RBAC Assessment
		rbacAssessment: *true | bool
		// +usage=Node components against the CIS benchmarks, read by a collector Job on each node (InfraAssessmentReports)
		// +ui:label=Infra Assessment
		infraAssessment: *true | bool
		// +usage=The compliance specs below, on their schedule (ClusterComplianceReports)
		// +ui:label=Cluster Compliance
		clusterCompliance: *true | bool
		// +usage=A software bill of materials for each image (SbomReports)
		// +ui:label=SBOM
		sbom: *true | bool
	})
	// +usage=The least severity a vulnerability needs to be reported
	// +ui:label=Minimum Severity
	minSeverity: *"UNKNOWN" | "LOW" | "MEDIUM" | "HIGH" | "CRITICAL"
	// +usage=Leave out vulnerabilities with no fix released yet, which nobody can act on. Default: true, as 3.1.2 had it; Trivy's own default is false
	// +ui:label=Ignore Unfixed
	ignoreUnfixed: *true | bool
	// +usage=Vulnerability and check IDs to leave out of every report, such as a CVE you have assessed
	// +ui:label=Ignore Vulnerabilities
	// +ui:placeholder=CVE-2024-3094
	ignoreVulnerabilities?: [...string]
	// +usage=Images never scanned, as glob patterns matched against the image reference, such as docker.io/library/busybox:*
	// +ui:label=Exclude Images
	// +ui:placeholder=docker.io/library/busybox:*
	excludeImages?: [...string]
	// +usage=Label keys that keep a workload from being scanned: one carrying any of them is skipped. Add the label with KubeVela's labels trait
	// +ui:label=Skip Labels
	// +ui:placeholder=trivy.example.com/skip
	skipLabels?: [...string]
	// +usage=How old a report gets before the operator deletes it and scans the workload again, as a duration such as 24h. Default: 24h
	// +ui:label=Rescan Interval
	// +ui:type=Duration
	// +ui:placeholder=24h
	rescanInterval: *"24h" | =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
	// +usage=The most scan Jobs running at once on each cluster. Default: 10
	// +ui:advanced
	// +ui:label=Concurrent Scans
	concurrentScans: *10 | int & >=1
	// +usage=How long a scan Job may run before the operator kills it, as a duration such as 20m. A large image, such as a 2 GB AI or data science one, can take longer than the default to pull and scan. Default: 5m
	// +ui:advanced
	// +ui:label=Scan Job Timeout
	// +ui:type=Duration
	// +ui:placeholder=5m
	scanJobTimeout: *"5m" | =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
	// +usage=How a scan Job reads an image. image: Trivy pulls the image from its registry and scans it. filesystem: the scan Job runs the workload's own image, already on the node, with Trivy copied in, and scans its files as root; faster for a large image, never pulled twice, but its counts can differ from image mode's. Default: image
	// +ui:advanced
	// +ui:label=Scan Mode
	scanMode: *"image" | "filesystem"
	// +usage=Run Trivy's built-in server: one per cluster, holding the vulnerability database on a volume claim, so each scan Job asks it rather than downloading the database itself. The claim is left behind on disable
	// +ui:label=Trivy Server
	server?: {
		// +usage=Size of the server's volume claim. Default: 5Gi
		// +ui:label=Storage Size
		// +ui:placeholder=5Gi
		// +ui:type=Memory
		storageSize: *"5Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass of the server's volume claim. Default: the cluster's default class
		// +ui:label=Storage Class Name
		storageClassName?: string
	}
	// +usage=The compliance specs the operator checks the cluster against, and when, with Cluster Compliance on in scanners
	// +ui:label=Compliance
	compliance: {
		// +usage=Specs to check, from those the chart ships: k8s-cis-1.23, k8s-nsa-1.0, k8s-pss-baseline-0.1, k8s-pss-restricted-0.1, eks-cis-1.4 and rke2-cis-1.24
		// +ui:label=Specs
		specs: *["k8s-cis-1.23", "k8s-nsa-1.0", "k8s-pss-baseline-0.1", "k8s-pss-restricted-0.1"] | [..."k8s-cis-1.23" | "k8s-nsa-1.0" | "k8s-pss-baseline-0.1" | "k8s-pss-restricted-0.1" | "eks-cis-1.4" | "rke2-cis-1.24"]
		// +usage=When to check them, as a cron schedule. Default: every six hours
		// +ui:label=Schedule
		// +ui:type=Cron
		// +ui:placeholder=0 */6 * * *
		schedule: *"0 */6 * * *" | string
	}
	// +usage=A ServiceMonitor for the operator's metrics, for the Prometheus operator to scrape. Each workload's findings carry its Application and component, as k8s_label_app_oam_dev_name and k8s_label_app_oam_dev_component
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Leave the Secret trivy-operator-trivy-config, which holds Trivy's credentials (a GitHub token, a database mirror's login, a Trivy server token), to be made apart: by hand, by GitOps or by external-secrets, in the namespace above on each cluster. Off, the chart makes it empty
	// +ui:advanced
	// +ui:label=Existing Secret
	existingSecret: *false | bool
	// +usage=CPU and memory for the operator. Default: the chart's, none set
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Operator Resources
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
	// +usage=CPU and memory for each scan Job, the pods that use the most. Default: 100m CPU and 100M memory requested, 500m CPU and 1Gi memory at most; the chart's 500M is less than Trivy's database download takes
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Scan Job Resources
	scanJobResources?: {
		// +usage=What it is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=100m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=100M
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most it may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:placeholder=500m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:placeholder=1Gi
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run the operator and the scan Jobs only on nodes with these labels. The node collector runs where it must, on each node it checks
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the operator and the scan Jobs tolerate, so they can run on nodes kept for them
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
	// +usage=Kubernetes affinity rules for the operator and each scan Job, as in a pod spec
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
	// +usage=PriorityClass for the operator and the scan Jobs
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class Name
	priorityClassName?: string
	// +usage=Registry to pull every image from instead of mirror.gcr.io and ghcr.io, such as a mirror: the operator's, Trivy's and the node collector's. Each image keeps its path under it, such as aquasec/trivy
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Registry Trivy downloads its vulnerability databases and its checks from instead of mirror.gcr.io, for a mirror or an air-gapped cluster. It keeps the paths aquasec/trivy-db, aquasec/trivy-java-db and aquasec/trivy-checks under it
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Database Registry
	// +ui:placeholder=registry.example.com
	databaseRegistry?: string
	// +usage=Secrets in the operator's namespace holding the credentials to pull its images. The Trivy and node collector images take the first alone
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// +usage=Ignored since 4.0.0. The CRDs are applied on every install and upgrade
	// +ui:hidden
	// +ui:label=Upgrade CRDs
	upgradeCRD: *false | bool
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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: trivy-operator
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations and guards, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
		// +usage=Deletes 3.1.2's HelmRelease aqua-trivy-system-helm, so Flux uninstalls its release, and waits until it has gone. Trivy Operator advises uninstalling before any upgrade; the CRDs and every report stay, and the operator writes its reports again once the new release runs. It runs unless switched off here
		// +ui:label=Uninstall 3.x
		"uninstall-3x": *true | bool
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
