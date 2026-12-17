parameter: {
	// +usage=KubeVirt release to install, with the CDI release paired with it: 1.10.0 (CDI 1.67.0) or 1.9.1 (CDI 1.66.1). The operators' objects are part of the addon, so a newer KubeVirt patch comes with a newer addon version. Upgrade one minor at a time; going back is refused
	// +ui:label=KubeVirt Version
	// +ui:optionLabel=1.10.0:1.10.0 (CDI 1.67.0)
	// +ui:optionLabel=1.9.1:1.9.1 (CDI 1.66.1)
	version: *"1.10.0" | "1.9.1"
	// +usage=Install the KubeVirt operator, and CDI's, on the clusters in clusters. Off, the addon installs only its definitions, for clusters that already run KubeVirt, such as OpenShift Virtualization or Harvester
	// +ui:label=Install Operators
	installOperators: *true | bool
	// +usage=Clusters to install KubeVirt on. Default: the hub only. Name the clusters with /dev/kvm on their nodes, and label each for your topologies
	// +ui:label=Clusters
	// +ui:optionsFrom=clusters
	clusters?: [...string]
	// +usage=Run VMs in QEMU's software emulation where a node has no /dev/kvm. Slow: for k3d, kind and CI, never production. Hardware virtualisation is still used where present
	// +ui:label=Software Emulation
	emulation: *false | bool
	// +usage=Install the Containerized Data Importer, which imports disk images into PersistentVolumeClaims for data-volume, golden-image and VMs booting from a dataSource or an import. Off where CDI comes from elsewhere
	// +ui:label=Containerized Data Importer
	cdi: *true | bool
	// +usage=Install the common instancetypes and preferences (u1.small, u1.medium, fedora, ubuntu and the rest), which a VM names for its size
	// +ui:label=Common Instancetypes
	commonInstancetypes: *true | bool
	// +usage=Replicas of each KubeVirt and CDI control-plane component: the operators, virt-api, virt-controller, and CDI's API server, controller and upload proxy. Use 1 on a one-node cluster such as k3d. Default: 2
	// +ui:label=Replicas
	replicas: *2 | int & >=1
	// +usage=Delete every VM, VM instance and DataVolume, with their disks, when the addon is disabled. Off, disabling waits until you have removed them yourself, and the addon sits deleting until then: nothing you run is lost by a disable
	// +ui:advanced
	// +ui:label=Remove Workloads on Disable
	removeWorkloadsOnDisable: *false | bool
	// +usage=What happens to running VMs when KubeVirt itself upgrades: live-migrate moves those that can to the new version and leaves the rest running on the old one until they restart; live-migrate-or-evict restarts those that can't migrate; none leaves them all until they restart
	// +ui:advanced
	// +ui:label=Workload Updates
	// +ui:optionLabel=live-migrate:Live migrate
	// +ui:optionLabel=live-migrate-or-evict:Live migrate, else restart
	// +ui:optionLabel=none:None
	workloadUpdate: *"live-migrate" | "live-migrate-or-evict" | "none"
	// +usage=KubeVirt feature gates to switch on or off, such as Snapshot, ImageVolume, VSOCK, PasstBinding, CPUManager, HostDevices or CrossArchitectureVirtualization. The names are KubeVirt's, for the version installed
	// +ui:advanced
	// +ui:label=Feature Gates
	// +ui:type=SwitchMap
	featureGates?: [string]: bool
	// +usage=Give Kubernetes' own admin, edit and view roles KubeVirt's and CDI's permissions, so anyone who may edit a namespace may run VMs in it and open their consoles. Off, nobody but cluster admins can use VMs until you bind KubeVirt's roles yourself
	// +ui:advanced
	// +ui:label=Role Aggregation
	roleAggregation: *true | bool
	// +usage=Have KubeVirt and CDI make ServiceMonitors and alert rules for the prometheus addon's Prometheus, in namespace monitoring, scraped by its prometheus-prometheus account
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=Registry and path to pull KubeVirt's and CDI's images from in place of quay.io/kubevirt, such as a mirror's registry.example.com/kubevirt
	// +ui:advanced
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com/kubevirt
	imageRegistry?: =~"^[^/\\s]+(/[^/\\s]+)*/?$"
	// +usage=Where the CRDs Jobs download KubeVirt's and CDI's release manifests, as each project's releases/download base. Default: GitHub releases. Set a mirror holding the same layout where clusters can't reach GitHub
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=Manifests URL
	manifestsURL?: {
		// +usage=KubeVirt's releases, then /v and the version, then /kubevirt-operator.yaml. Default: https://github.com/kubevirt/kubevirt/releases/download
		// +ui:label=KubeVirt
		kubevirt?: =~"^https?://"
		// +usage=CDI's releases, then /v and the version, then /cdi-operator.yaml. Default: https://github.com/kubevirt/containerized-data-importer/releases/download
		// +ui:label=CDI
		cdi?: =~"^https?://"
	}
	// +usage=Run the operators and KubeVirt's and CDI's control planes only on nodes with these labels. Default: the operators' own, Linux nodes
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints the operators and the control planes tolerate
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
	}]	// +usage=Kubernetes affinity rules for the operators and the control planes, as in a pod spec. Default: KubeVirt's operator on control-plane nodes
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
	// +usage=Where VMs may run: the nodes that run KubeVirt's handler, so the nodes with /dev/kvm. Default: every Linux node
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=VM Nodes
	vmNodes?: {
		// +usage=Run VMs only on nodes with these labels
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the VM nodes carry that KubeVirt's handler and VMs tolerate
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
		// +usage=Kubernetes node affinity rules for the VM nodes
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
	}
	// +usage=KubeVirt and CDI settings the parameters above don't cover, merged over each custom resource's spec, winning over the parameters: KubeVirt's migrations, certificateRotateStrategy or customizeComponents, CDI's config, and the rest of each spec
	// +ui:advanced
	// +ui:label=Overrides
	overrides?: {
		// +usage=Merged over the KubeVirt custom resource's spec, as in KubeVirt's API reference
		// +ui:label=KubeVirt
		// +ui:type=YAML
		kubevirt?: {...}
		// +usage=Merged over the CDI custom resource's spec, as in CDI's API reference
		// +ui:label=CDI
		// +ui:type=YAML
		cdi?: {...}
	}
	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=How the addon's checks run: before the install, and after it
	// +ui:advanced
	// +ui:section=Install
	// +ui:label=Checks
	migration: {
		// +usage=Image that runs the checks, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		image?: string
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
