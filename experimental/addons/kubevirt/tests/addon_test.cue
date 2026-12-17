import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// kubevirt/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-kubevirt"
	spec: components: [{
		properties: {
			objects: [
				for n in ["vm", "data-volume", "golden-image"] {
					kind: "ComponentDefinition"
					metadata: name: "kubevirt-v1alpha1-\(n)"
					spec: {crate: "kubevirt", apiVersion: "v1alpha1"}
				},
				{
					kind: "TraitDefinition"
					metadata: name: "kubevirt-v1alpha1-expose"
					spec: {crate: "kubevirt", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

// The KubeVirt custom resource, as the defaults render it.
_kubevirtCR: {
	apiVersion: "kubevirt.io/v1"
	kind:       "KubeVirt"
	metadata: {name: "kubevirt", namespace: "kubevirt"}
	spec: {
		certificateRotateStrategy: {}
		customizeComponents: {}
		imagePullPolicy:   "IfNotPresent"
		uninstallStrategy: "BlockUninstallIfWorkloadsExist"
		workloadUpdateStrategy: workloadUpdateMethods: ["LiveMigrate"] @exact()
		infra: {replicas: 2, nodePlacement?: _|_}
		workloads?: _|_
		imageRegistry?: _|_
		monitorNamespace?: _|_
		configuration: {
			imagePullPolicy: "IfNotPresent"
			developerConfiguration: {featureGates: [] @exact(), useEmulation?: _|_}
			commonInstancetypesDeployment: enabled: true
			roleAggregationStrategy: "AggregateToDefault"
		}
	}
}

_cdiCR: {
	apiVersion: "cdi.kubevirt.io/v1beta1"
	kind:       "CDI"
	metadata: {name: "cdi", namespace?: _|_}
	spec: {
		imagePullPolicy:   "IfNotPresent"
		uninstallStrategy: "BlockUninstallIfWorkloadsExist"
		config: featureGates: ["HonorWaitForFirstConsumer"] @exact()
		infra: {
			nodeSelector: {"kubernetes.io/os": "linux"} @exact()
			apiServerReplicas:   2
			deploymentReplicas:  2
			uploadProxyReplicas: 2
		}
		workload: nodeSelector: {"kubernetes.io/os": "linux"} @exact()
	}
}

// The CRDs Job of one project: the operator manifest's CRD alone, from the release.
#CRDJob: {
	project: string
	version: string
	base:    string
	crd:     string
	out: {
		name: =~"^\(project)-crds-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["\(project)-crds-access"]
		properties: {
			image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
			restart: "OnFailure"
			cmd: ["sh", "-c", =~"yq 'select\\(.kind == \"CustomResourceDefinition\" and .metadata.name == strenv\\(CRD\\)\\)'"]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "FIELD_MANAGER", value: "\(project)-addon"},
				{name: "BASE", value: base},
				{name: "VERSION", value: version},
				{name: "CRD", value: crd},
			] @exact()
		}
		traits: [{type: "service-account", properties: name: "\(project)-crds"}, {type: "json-patch"}] @exact()
	}
}

"installs KubeVirt 1.10.0 and CDI 1.67.0 on the hub, CRDs first, then each operator, then its custom resource": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "crate-kubevirt": _crateDefs
		application: spec: {
			components: [
				{name: "kubevirt-crds-access"},
				(#CRDJob & {project: "kubevirt", version: "1.10.0", base: "https://github.com/kubevirt/kubevirt/releases/download", crd: "kubevirts.kubevirt.io"}).out,
				{name: "kubevirt-namespace", type: "k8s-objects", dependsOn?: _|_, properties: objects: [{kind: "Namespace", metadata: {name: "kubevirt", labels: "pod-security.kubernetes.io/enforce": "privileged"}}] @exact()},
				{name: "kubevirt-operator", type: "k8s-objects", dependsOn: [=~"^kubevirt-crds-[0-9a-f]{10}$", "kubevirt-namespace"] @exact(), properties: kstatus: enabled: true},
				{name: "kubevirt", type: "k8s-objects", dependsOn: ["kubevirt-operator"] @exact(), properties: objects: [_kubevirtCR] @exact()},
				{name: "cdi-crds-access"},
				(#CRDJob & {project: "cdi", version: "1.67.0", base: "https://github.com/kubevirt/containerized-data-importer/releases/download", crd: "cdis.cdi.kubevirt.io"}).out,
				{name: "cdi-namespace", properties: objects: [{kind: "Namespace", metadata: name: "cdi"}] @exact()},
				{name: "cdi-operator", type: "k8s-objects", dependsOn: [=~"^cdi-crds-[0-9a-f]{10}$", "cdi-namespace"] @exact(), properties: kstatus: enabled: true},
				{name: "cdi", type: "k8s-objects", dependsOn: ["cdi-operator"] @exact(), properties: objects: [_cdiCR] @exact()},
				{name: "kubevirt-migrations"},
				{name: "kubevirt-guard-access"},
				{name: =~"^guard-"},
				{name: "kubevirt-verify-access"},
				{name: =~"^verify-"},
				{name: "crate-kubevirt"},
			] @exact()
			policies: [
				{type: "topology", name: "deploy-kubevirt", properties: clusters: ["local"] @exact()},
				{type: "override", name: "kubevirt-components", properties: selector: ["kubevirt-crds-access", =~"^kubevirt-crds-", "kubevirt-namespace", "kubevirt-operator", "kubevirt", "cdi-crds-access", =~"^cdi-crds-", "cdi-namespace", "cdi-operator", "cdi"] @exact()},
				{type: "garbage-collect", name: "kubevirt-gc-order", properties: order: "dependency"},
				{type: "garbage-collect", name: "kubevirt-crds-clean-up", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
				{type: "garbage-collect", name: "cdi-crds-clean-up"},
				{type: "override", name: "kubevirt-guard"},
				{type: "override", name: "kubevirt-verify"},
				{type: "apply-once", name: "kubevirt-guard-once"},
			] @exact()
			workflow: steps: [
				{name: "guard", type: "deploy", properties: policies: ["deploy-kubevirt", "kubevirt-guard"]},
				{name: "guard-clean-up", type: "kubevirt-install-check", properties: {check: "remove", namespace: "kubevirt"}},
				{name: "deploy", type: "deploy", properties: policies: ["deploy-kubevirt", "kubevirt-components"] @exact()},
				{name: "verify", type: "deploy", properties: policies: ["deploy-kubevirt", "kubevirt-verify"]},
				{name: "verify-clean-up", type: "kubevirt-install-check"},
				{name: "crate-kubevirt"},
			] @exact()
		}
	}
}

"the operators are upstream's objects, all but the CRD and the namespace, which come first": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "kubevirt-operator": properties: objects: [
			{kind: "PriorityClass", metadata: name: "kubevirt-cluster-critical"},
			{kind: "ClusterRole", metadata: name: "kubevirt.io:operator"},
			{kind: "ServiceAccount", metadata: name: "kubevirt-operator"},
			{kind: "Role", metadata: name: "kubevirt-operator"},
			{kind: "RoleBinding", metadata: name: "kubevirt-operator-rolebinding"},
			{kind: "ClusterRole", metadata: name: "kubevirt-operator"},
			{kind: "ClusterRoleBinding", metadata: name: "kubevirt-operator"},
			{kind: "Deployment", metadata: {name: "virt-operator", namespace: "kubevirt"}, spec: {
				replicas: 2
				template: spec: {
					containers: [{
						image: "quay.io/kubevirt/virt-operator:v1.10.0"
						env: [{name: "VIRT_OPERATOR_IMAGE", value: "quay.io/kubevirt/virt-operator:v1.10.0"}, {name: "WATCH_NAMESPACE"}, {name: "KUBEVIRT_VERSION", value: "v1.10.0"}] @exact()
					}]
					nodeSelector: {"kubernetes.io/os": "linux"} @exact()
					priorityClassName: "kubevirt-cluster-critical"
					affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: _
					tolerations: [_, _, _]
				}
			}},
		] @exact()
		components: "cdi-operator": properties: objects: [
			{kind: "ClusterRole", metadata: name: "cdi-operator-cluster"},
			{kind: "ClusterRoleBinding"},
			{kind: "ServiceAccount"},
			{kind: "Role"},
			{kind: "RoleBinding"},
			{kind: "Deployment", metadata: name: "cdi-operator", spec: {replicas: 2, template: spec: containers: [{image: "quay.io/kubevirt/cdi-operator:v1.67.0"}]}},
		] @exact()
	}
}

"1.9.1 installs its own operators and CRDs, with CDI 1.66.1": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.9.1"
	expect: {
		components: "kubevirt-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{image: "quay.io/kubevirt/virt-operator:v1.9.1"}]}] @contains()
		components: "cdi-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{image: "quay.io/kubevirt/cdi-operator:v1.66.1"}]}] @contains()
		application: spec: components: [
			{name: =~"^kubevirt-crds-", properties: env: [{name: "VERSION", value: "1.9.1"}] @contains()},
			{name: =~"^cdi-crds-", properties: env: [{name: "VERSION", value: "1.66.1"}] @contains()},
		] @contains()
	}
}

"another version's CRDs Job is another Job": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.9.1"
	expect: application: spec: components: [{name: "kubevirt-crds-3a1f5e7f0d"}] @contains() @not()
}

"refuses a version the addon doesn't carry": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.8.4"
	expect: error: _
}

"installOperators=false installs the definitions alone, with no Job, operator, check or workflow": test.#AddonRender & {
	addon: ".."
	parameter: installOperators: false
	expect: {
		components: "crate-kubevirt": _crateDefs
		components: "kubevirt-operator"?:     _|_
		components: "kubevirt-migrations"?:   _|_
		components: "kubevirt-guard-access"?: _|_
		application: spec: {
			components: [{name: "crate-kubevirt"}] @exact()
			policies: [{name: "kubevirt-components" | "kubevirt-gc-order" | =~"-crds-clean-up$" | "kubevirt-guard" | "kubevirt-verify"}] @contains() @not()
			workflow: steps: [{name: "deploy" | "guard" | "verify"}] @contains() @not()
		}
	}
}

"cdi=false drops CDI's Job, operator and custom resource": test.#AddonRender & {
	addon: ".."
	parameter: cdi: false
	expect: {
		components: "cdi-operator"?:    _|_
		components: "cdi"?:             _|_
		components: "cdi-crds-access"?: _|_
		components: "cdi-namespace"?:   _|_
		components: "kubevirt":         _
		application: spec: policies: [{name: "cdi-crds-clean-up"}] @contains() @not()
	}
}

"clusters places KubeVirt on the named clusters, the hub no longer among them": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["metal-eu", "metal-us"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-kubevirt", properties: clusters: ["metal-eu", "metal-us"] @exact()}] @contains()
}

"emulation reaches the KubeVirt custom resource and the check": test.#AddonRender & {
	addon: ".."
	parameter: emulation: true
	expect: {
		components: "kubevirt": properties: objects: [{spec: configuration: developerConfiguration: useEmulation: true}]
		application: spec: components: [{name: =~"^verify-", properties: cmd: [_, _, _, _, "verify", _, =~#""emulation":true"#]}] @contains()
	}
}

"replicas reaches the operators and every control plane": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 1
	expect: {
		components: "kubevirt": properties: objects: [{spec: infra: replicas: 1}]
		components: "cdi": properties: objects: [{spec: infra: {apiServerReplicas: 1, deploymentReplicas: 1, uploadProxyReplicas: 1}}]
		components: "kubevirt-operator": properties: objects: [{kind: "Deployment", spec: replicas: 1}] @contains()
		components: "cdi-operator": properties: objects: [{kind: "Deployment", spec: replicas: 1}] @contains()
	}
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error: _
}

"removeWorkloadsOnDisable sets both custom resources to remove their workloads": test.#AddonRender & {
	addon: ".."
	parameter: removeWorkloadsOnDisable: true
	expect: {
		components: "kubevirt": properties: objects: [{spec: uninstallStrategy: "RemoveWorkloads"}]
		components: "cdi": properties: objects: [{spec: uninstallStrategy: "RemoveWorkloads"}]
	}
}

"workloadUpdate none leaves running VMs on the old version": test.#AddonRender & {
	addon: ".."
	parameter: workloadUpdate: "none"
	expect: components: "kubevirt": properties: objects: [{spec: workloadUpdateStrategy: workloadUpdateMethods: [] @exact()}]
}

"workloadUpdate live-migrate-or-evict restarts what can't migrate": test.#AddonRender & {
	addon: ".."
	parameter: workloadUpdate: "live-migrate-or-evict"
	expect: components: "kubevirt": properties: objects: [{spec: workloadUpdateStrategy: workloadUpdateMethods: ["LiveMigrate", "Evict"] @exact()}]
}

"featureGates lists the gates switched on, and none switched off": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {Snapshot: true, VSOCK: true, HostDevices: false}
	expect: components: "kubevirt": properties: objects: [{spec: configuration: developerConfiguration: featureGates: ["Snapshot", "VSOCK"] @exact()}]
}

"commonInstancetypes=false stops KubeVirt deploying them": test.#AddonRender & {
	addon: ".."
	parameter: commonInstancetypes: false
	expect: components: "kubevirt": properties: objects: [{spec: configuration: commonInstancetypesDeployment: enabled: false}]
}

"roleAggregation=false leaves the roles to be bound by hand": test.#AddonRender & {
	addon: ".."
	parameter: roleAggregation: false
	expect: components: "kubevirt": properties: objects: [{spec: configuration: roleAggregationStrategy: "Manual"}]
}

"monitoring points KubeVirt and CDI at the prometheus addon's Prometheus": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: {
		components: "kubevirt": properties: objects: [{spec: {monitorNamespace: "monitoring", monitorAccount: "prometheus-prometheus"}}]
		components: "cdi-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{env: [{name: "MONITORING_NAMESPACE", value: "monitoring"}] @contains()}]}] @contains()
	}
}

"imageRegistry moves every image onto the mirror, the operators' env included": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com/kubevirt/"
	expect: {
		components: "kubevirt": properties: objects: [{spec: imageRegistry: "registry.example.com/kubevirt"}]
		components: "kubevirt-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{
			image: "registry.example.com/kubevirt/virt-operator:v1.10.0"
			env: [{name: "VIRT_OPERATOR_IMAGE", value: "registry.example.com/kubevirt/virt-operator:v1.10.0"}, {name: "WATCH_NAMESPACE"}, {name: "KUBEVIRT_VERSION", value: "v1.10.0"}] @exact()
		}]}] @contains()
		components: "cdi-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{
			image: "registry.example.com/kubevirt/cdi-operator:v1.67.0"
			env: [
				{name: "CONTROLLER_IMAGE", value: "registry.example.com/kubevirt/cdi-controller:v1.67.0"},
				{name: "IMPORTER_IMAGE", value: "registry.example.com/kubevirt/cdi-importer:v1.67.0"},
				{name: "PULL_POLICY", value: "IfNotPresent"},
			] @contains()
		}]}] @contains()
	}
}

"refuses an image registry with spaces": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry example.com"
	expect: error: _
}

"manifestsURL names mirrors for both CRDs Jobs": test.#AddonRender & {
	addon: ".."
	parameter: manifestsURL: {kubevirt: "https://mirror.example.com/kubevirt/", cdi: "https://mirror.example.com/cdi"}
	expect: application: spec: components: [
		{name: =~"^kubevirt-crds-", properties: env: [{name: "BASE", value: "https://mirror.example.com/kubevirt"}] @contains()},
		{name: =~"^cdi-crds-", properties: env: [{name: "BASE", value: "https://mirror.example.com/cdi"}] @contains()},
	] @contains()
}

_tolerations: [{key: "dedicated", operator: "Equal", value: "infra", effect: "NoSchedule"}]
_affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "infra", operator: "Exists"}]}]

"nodeSelector, tolerations and affinity place the operators and the control planes": test.#AddonRender & {
	addon: ".."
	parameter: {nodeSelector: {infra: "true"}, tolerations: _tolerations, affinity: _affinity}
	expect: {
		components: "kubevirt": properties: objects: [{spec: infra: nodePlacement: {nodeSelector: {infra: "true"} @exact(), tolerations: _tolerations, affinity: _affinity}}]
		components: "cdi": properties: objects: [{spec: infra: {nodeSelector: {infra: "true"} @exact(), tolerations: _tolerations, affinity: _affinity}}]
		components: "kubevirt-operator": properties: objects: [{kind: "Deployment", spec: template: spec: {
			nodeSelector: {infra: "true"} @exact()
			tolerations: _tolerations @exact()
			affinity: _affinity & {podAntiAffinity?: _|_}
		}}] @contains()
		components: "cdi-operator": properties: objects: [{kind: "Deployment", spec: template: spec: {nodeSelector: {infra: "true"} @exact(), tolerations: _tolerations @exact()}}] @contains()
	}
}

"vmNodes places KubeVirt's handler and CDI's workloads": test.#AddonRender & {
	addon: ".."
	parameter: vmNodes: {nodeSelector: {kvm: "true"}, tolerations: _tolerations}
	expect: {
		components: "kubevirt": properties: objects: [{spec: workloads: nodePlacement: {nodeSelector: {kvm: "true"}, tolerations: _tolerations}}]
		components: "cdi": properties: objects: [{spec: workload: {nodeSelector: {kvm: "true"} @exact(), tolerations: _tolerations}}]
	}
}

"overrides win over the parameters, even those set": test.#AddonRender & {
	addon: ".."
	parameter: {
		emulation: true
		replicas:  1
		overrides: {
			kubevirt: {
				configuration: {
					migrations: {parallelMigrationsPerCluster: 2, bandwidthPerMigration: "64Mi"}
					developerConfiguration: useEmulation: false
				}
				infra: replicas: 3
			}
			cdi: config: featureGates: ["HonorWaitForFirstConsumer", "DataVolumeClaimAdoption"]
		}
	}
	expect: {
		components: "kubevirt": properties: objects: [{spec: {
			configuration: {
				migrations: {parallelMigrationsPerCluster: 2, bandwidthPerMigration: "64Mi"}
				developerConfiguration: useEmulation: false
				roleAggregationStrategy: "AggregateToDefault"
			}
			infra: replicas: 3
			uninstallStrategy: "BlockUninstallIfWorkloadsExist"
		}}]
		components: "cdi": properties: objects: [{spec: {config: featureGates: ["HonorWaitForFirstConsumer", "DataVolumeClaimAdoption"] @exact(), infra: apiServerReplicas: 1}}]
	}
}

// vela def test applies no upgrades: rules (kubevela#7969): the refused minor skip and downgrade are proved on k3d.

"an upgrade from 1.9.1 to 1.10.0 moves the operators and the CRDs Jobs, checking again before and after": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "1.9.1"
	parameter: version:          "1.10.0"
	expect: {
		components: "kubevirt-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{image: "quay.io/kubevirt/virt-operator:v1.10.0"}]}] @contains()
		components: "cdi-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{image: "quay.io/kubevirt/cdi-operator:v1.67.0"}]}] @contains()
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}, {name: "crate-kubevirt"}] @exact()
	}
}

"refuses a manifests mirror that isn't a URL": test.#AddonRender & {
	addon: ".."
	parameter: manifestsURL: kubevirt: "mirror.example.com/kubevirt"
	expect: error: _
}
