import (
	"strings"
	"vela/test"
)

_repo: "https://ray-project.github.io/kuberay-helm"

// The four CRDs the CRDs Job applies for KubeRay _v, as the Job's CRDS variable.
_crdURLs: {
	_ver:  string
	_root: string
	str: strings.Join([for p in ["rayclusters", "raycronjobs", "rayjobs", "rayservices"] {
		"\(_root)/v\(_ver)/ray-operator/config/crd/bases/ray.io_\(p).yaml"
	}], " ")
}

// The Job applying KubeRay's CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	_v:    *"1.8.0" | string
	_base: *"https://raw.githubusercontent.com/kuberay-project/kuberay" | string
	name: =~"^kuberay-operator-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["kuberay-operator-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: (_crdURLs & {_ver: _v, _root: _base}).str}, {name: "FIELD_MANAGER", value: "kuberay-operator-addon"}] @exact()
	}
	traits: [{type: "service-account", properties: name: "kuberay-operator-crds"}, {type: "json-patch"}]
}

// The check that no other KubeRay operator runs where this one goes, ahead of the deploy.
_existing: {
	name: "kuberay-existing"
	type: "kuberay-check"
	properties: {policies: ["deploy-kuberay"], namespace: "ray-system", release: "kuberay-operator"} @exact()
}

// The workflow on the vela installer: KubeVela adds the crate's own step to a workflow the addon writes.
_steps: [
	{name: "install-owners", type: "kuberay-install-check", properties: crdNames: ["rayclusters.ray.io", "rayjobs.ray.io", "rayservices.ray.io", "raycronjobs.ray.io"]},
	_existing,
	{name: "deploy", type: "deploy", properties: {policies: ["deploy-kuberay", "kuberay-chart"]} @exact()},
	{name: "deploy-hub", type: "deploy", properties: {policies: ["deploy-kuberay-hub", "kuberay-hub"]} @exact()},
	{name: "crate-kuberay", type: "apply-component"},
]

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-kuberay"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["ray-cluster", "ray-job", "ray-service"]
					WorkflowStepDefinition: ["wait"]
				} for n in names {
					kind: k
					metadata: name: "kuberay-v1alpha1-\(n)"
					spec: {crate: "kuberay", apiVersion: "v1alpha1"}
				},
			] @exact()
		}
	}]
}]

_values: properties: values: _

"installs the KubeRay 1.8.0 operator into ray-system on every cluster, its CRDs from a Job first": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "kuberay-operator": {
			type: "helmchart"
			dependsOn: [=~"^kuberay-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "kuberay-operator", repoURL: _repo, version: "1.8.0"}
				release: {name: "kuberay-operator", namespace: "ray-system"}
				healthStatus: [{resource: {kind: "Deployment", name: "kuberay-operator"}, condition: type: "Available"}] @exact()
				options: includeCRDs: false
				values: {
					replicas: 1
					image: {tag: "v1.8.0"} @exact()
					rbacEnable: true
					annotations: {"kuberay.addons.oam.dev/batch-scheduler": "none"} @exact()
					webhooks: {enabled: false} @exact()
					metrics: {serviceMonitor: {enabled: false} @exact()} @exact()
				} @exact()
			}
		}
		components: "crate-kuberay": _crateDefs
		application: spec: {
			components: [
				{name: "kuberay-operator"},
				{name: "kuberay-operator-crds-access"},
				_crdsJob,
				{name: "kuberay-topology"},
				{name: "crate-kuberay"},
			] @exact()
			policies: [
				{type: "take-over", name: "kuberay-operator-take-over", properties: rules: [
					{selector: {componentNames: ["kuberay-operator"], resourceTypes: ["ConfigMap"], resourceNames: ["kuberay-operator-helm-release"]} @exact()},
				] @exact()},
				{type: "garbage-collect", name: "kuberay-operator-crds-clean-up"},
				{type: "topology", name: "deploy-kuberay", properties: {clusterLabelSelector: {}} @exact()},
				{type: "topology", name: "deploy-kuberay-hub", properties: {clusters: ["local"]} @exact()},
				{type: "override", name: "kuberay-chart", properties: selector: ["kuberay-operator", "kuberay-operator-crds-access", =~"^kuberay-operator-crds-[0-9a-f]{10}$"]},
				{type: "override", name: "kuberay-hub", properties: selector: ["kuberay-topology"]},
			] @exact()
			workflow: {
				steps: _steps @exact()
			}
		}
		plan: scenarios: {"kuberay-chart": true, flux: false, argo: false, volcano: false, webhooks: false}
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "kuberay-operator-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "kuberay-operator-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			subjects: [{kind: "ServiceAccount", name: "kuberay-operator-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"version 1.7.3 runs its own operator image and applies its own CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.7.3"
	expect: {
		components: "kuberay-operator": properties: {
			chart: version: "1.7.3"
			values: image: tag: "v1.7.3"
		}
		application: spec: {
			components: [_crdsJob & {_v: "1.7.3"}] @contains()
		}
	}
}

"refuses a chart older than 1.7.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.6.2"
	expect: error:      =~"version 1\\.6\\.2 is older than 1\\.7\\.0, the oldest this addon supports"
}

"refuses a range, as the CRDs Job applies one release's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "~1.8.0"
	expect: error:      =~"version ~1\\.8\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses KubeRay 2, which this addon has no definitions for": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.0.0"
	expect: error:      =~"version 2\\.0\\.0 is major 2: this addon has definitions for major 1"
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/kuberay/"
	expect: application: spec: {
		components: [_crdsJob & {_base: "https://mirror.example.com/kuberay"}] @contains()
	}
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "default"
	expect: {
		components: "kuberay-operator": properties: release: namespace: "default"
		application: spec: workflow: steps: [_, {properties: namespace: "default"}, _, _, _]
	}
}

"releaseName names the release; the operator's Deployment keeps its name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "ray"
	expect: {
		components: "kuberay-operator": properties: {
			release: name: "ray"
			healthStatus: [{resource: name: "kuberay-operator"}]
		}
		application: spec: workflow: steps: [_, {properties: release: "ray"}, _, _, _]
	}
}

"replicas reach the operator": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: "kuberay-operator": _values & {properties: values: replicas: 2}
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error:       =~"0"
}

"batchScheduler volcano sets the operator's scheduler, and its pod annotation restarts it on a change": test.#AddonRender & {
	addon: ".."
	parameter: batchScheduler: "volcano"
	expect: {
		components: "kuberay-operator": properties: values: {
			batchScheduler: {name: "volcano"} @exact()
			annotations: "kuberay.addons.oam.dev/batch-scheduler": "volcano"
		}
		plan: {
			scenarios: volcano: true
			dependencies: [{name: "volcano", version: ">=2.0.0"}] @contains()
		}
	}
}

"batchScheduler yunikorn, kai-scheduler and scheduler-plugins each set the scheduler, with no dependency": test.#AddonRender & {
	addon: ".."
	parameter: batchScheduler: "kai-scheduler"
	expect: {
		components: "kuberay-operator": properties: values: {
			batchScheduler: {name: "kai-scheduler"} @exact()
			annotations: "kuberay.addons.oam.dev/batch-scheduler": "kai-scheduler"
		}
		plan: {
			scenarios: volcano: false
			dependencies: [{name: "volcano"}] @contains() @not()
		}
	}
}

"batchScheduler yunikorn": test.#AddonRender & {
	addon: ".."
	parameter: batchScheduler: "yunikorn"
	expect: components: "kuberay-operator": properties: values: {
		batchScheduler: {name: "yunikorn"} @exact()
	}
}

"batchScheduler scheduler-plugins": test.#AddonRender & {
	addon: ".."
	parameter: batchScheduler: "scheduler-plugins"
	expect: components: "kuberay-operator": properties: values: {
		batchScheduler: {name: "scheduler-plugins"} @exact()
	}
}

"refuses a batch scheduler KubeRay doesn't know": test.#AddonRender & {
	addon: ".."
	parameter: batchScheduler: "kueue"
	expect: error:             =~"kueue"
}

"with the definitions alone, volcano is no dependency: the scenario needs the chart": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, batchScheduler: "volcano"}
	expect: plan: scenarios: volcano: false
}

"webhooks turn on KubeRay's admission webhooks, with cert-manager 3 as a dependency": test.#AddonRender & {
	addon: ".."
	parameter: webhooks: true
	expect: {
		components: "kuberay-operator": properties: values: {
			webhooks: {enabled: true} @exact()
		}
		plan: {
			scenarios: webhooks: true
			dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"refuses webhooks on KubeRay 1.7, whose chart has none": test.#AddonRender & {
	addon: ".."
	parameter: {version: "1.7.3", webhooks: true}
	expect: error: =~"webhooks need KubeRay 1\\.8\\.0 or later, and version is 1\\.7\\.3"
}

"refuses webhooks with watchNamespaces, as the chart does": test.#AddonRender & {
	addon: ".."
	parameter: {webhooks: true, watchNamespaces: ["ml"]}
	expect: error: =~"webhooks can't go with watchNamespaces: the webhook configurations are cluster-wide, and the operator then holds Roles in those namespaces alone"
}

"featureGates turn one gate on and keep the chart's others, as the list the chart takes": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {RayCronJob: true, RayJobDeletionPolicy: false}
	expect: components: "kuberay-operator": properties: values: {
		featureGates: [
			{name: "RayClusterStatusConditions", enabled: true},
			{name: "RayJobDeletionPolicy", enabled: false},
			{name: "RayMultiHostIndexing", enabled: true},
			{name: "RayServiceIncrementalUpgrade", enabled: true},
			{name: "RayCronJob", enabled: true},
			{name: "RayClusterMTLS", enabled: false},
			{name: "RayClusterNetworkPolicy", enabled: false},
			{name: "RayClusterHistoryServer", enabled: false},
			{name: "RayNodeEventForwarder", enabled: false},
			{name: "NodeLabelDelivery", enabled: false},
		] @exact()
	}
}

"featureGates on 1.7 keep 1.7's chart list, and add a gate the chart doesn't list after it": test.#AddonRender & {
	addon: ".."
	parameter: {version: "1.7.3", featureGates: {SidecarSubmitterRestart: true}}
	expect: components: "kuberay-operator": properties: values: {
		featureGates: [
			{name: "RayClusterStatusConditions", enabled: true},
			{name: "RayJobDeletionPolicy", enabled: true},
			{name: "RayMultiHostIndexing", enabled: true},
			{name: "RayServiceIncrementalUpgrade", enabled: true},
			{name: "RayCronJob", enabled: false},
			{name: "RayClusterMTLS", enabled: false},
			{name: "RayClusterNetworkPolicy", enabled: false},
			{name: "RayClusterHistoryServer", enabled: false},
			{name: "SidecarSubmitterRestart", enabled: true},
		] @exact()
	}
}

"refuses a gate the operator doesn't know, which would stop it starting": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: RayCronJobs: true
	expect: error: =~"featureGates: KubeRay 1\\.8 has no gate RayCronJobs"
}

"refuses a 1.8 gate on 1.7": test.#AddonRender & {
	addon: ".."
	parameter: {version: "1.7.3", featureGates: RayNodeEventForwarder: true}
	expect: error: =~"featureGates: KubeRay 1\\.7 has no gate RayNodeEventForwarder"
}

"refuses KubernetesWAS below Kubernetes 1.37": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.35.2"}
	parameter: featureGates: KubernetesWAS: true
	expect: error: =~"featureGates: KubernetesWAS gang-schedules through scheduling.k8s.io/v1alpha3, which needs Kubernetes 1.37 or later, and this cluster runs 1.35"
}

"takes KubernetesWAS on Kubernetes 1.37": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.37.0"}
	parameter: featureGates: KubernetesWAS: true
	expect: components: "kuberay-operator": properties: values: {
		featureGates: [{name: "KubernetesWAS", enabled: true}] @contains()
	}
}

"takes KubernetesWAS turned off on any cluster": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.35.2"}
	parameter: featureGates: KubernetesWAS: false
	expect: components: "kuberay-operator": properties: values: {
		featureGates: [{name: "KubernetesWAS", enabled: false}] @contains()
	}
}

"watchNamespaces narrows the operator to them, with Roles there instead of ClusterRoles": test.#AddonRender & {
	addon: ".."
	parameter: watchNamespaces: ["ml", "research"]
	expect: components: "kuberay-operator": properties: values: {
		singleNamespaceInstall: true
		watchNamespace: ["ml", "research"] @exact()
	}
}

"monitoring adds the chart's ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "kuberay-operator": properties: values: {
		metrics: {serviceMonitor: {enabled: true} @exact()} @exact()
	}
}

"resources and scheduling reach the operator's pod": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: {cpu: "500m", memory: "1Gi"}}
		nodeSelector: role: "system"
		tolerations: [{key: "system", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["arm64"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "kuberay-operator": properties: values: {
		resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: {cpu: "500m", memory: "1Gi"}} @exact()
		nodeSelector: {role: "system"} @exact()
		tolerations: [{key: "system", operator: "Exists", effect: "NoSchedule"}] @exact()
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["arm64"]}]}]
		priorityClassName: "system-cluster-critical"
	}
}

"refuses a toleration with an effect Kubernetes doesn't have": test.#AddonRender & {
	addon: ".."
	parameter: tolerations: [{key: "x", operator: "Exists", effect: "NoRun"}]
	expect: error: =~"NoRun"
}

"imageRegistry mirrors the operator image, and imagePullSecrets reach its pod": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: "kuberay-operator": properties: values: {
		image: {repository: "registry.example.com/kuberay/operator", tag: "v1.8.0"} @exact()
		imagePullSecrets: [{name: "mirror-creds"}] @exact()
	}
}

"values win over a parameter": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {replicas: 3, reconcileConcurrency: 4}}
	expect: components: "kuberay-operator": properties: values: {replicas: 3, reconcileConcurrency: 4}
}

"the resource tree rules show what KubeRay makes for each kind, Volcano's PodGroup included, on the hub": test.#AddonRender & {
	addon: ".."
	expect: components: "kuberay-topology": {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {
				name:      "kuberay-topology"
				namespace: "vela-system"
				labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "json"}
			}
			data: rules: #"[{"parentResourceType":{"group":"ray.io","kind":"RayCluster"},"childrenResourceType":[{"apiVersion":"v1","kind":"Pod"},{"apiVersion":"v1","kind":"Service"},{"apiVersion":"scheduling.volcano.sh/v1beta1","kind":"PodGroup"}]},{"parentResourceType":{"group":"ray.io","kind":"RayJob"},"childrenResourceType":[{"apiVersion":"ray.io/v1","kind":"RayCluster"},{"apiVersion":"batch/v1","kind":"Job"},{"apiVersion":"scheduling.volcano.sh/v1beta1","kind":"PodGroup"}]},{"parentResourceType":{"group":"ray.io","kind":"RayService"},"childrenResourceType":[{"apiVersion":"ray.io/v1","kind":"RayCluster"},{"apiVersion":"v1","kind":"Service"}]}]"#
		}]
	}
}

"clusters names where KubeRay goes, and the tree rules stay on the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["gpu"]
	expect: application: spec: {
		policies: [{
			name: "deploy-kuberay"
			properties: {clusters: ["gpu"]} @exact()
		}, {
			name: "deploy-kuberay-hub"
			properties: clusters: ["local"]
		}] @contains()
	}
}

"flux: a HelmRepository and a HelmRelease without the chart's CRDs, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "kuberay-operator": {
			type: "k8s-objects"
			dependsOn: [=~"^kuberay-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: _repo
				}, {
					kind: "HelmRelease"
					spec: {
						targetNamespace: "ray-system"
						chart: spec: {chart: "kuberay-operator", version: "1.8.0"}
						install: crds: "Skip"
						upgrade: crds: "Skip"
						values: image: tag: "v1.8.0"
					}
				}] @exact()
			}
		}
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
		application: spec: workflow: {
			steps: [{name: "install-owners"}, {name: "kuberay-existing"}, {name: "deploy"}, {name: "deploy-hub"}, {name: "install-ready", properties: {installWith: "flux", policies: ["deploy-kuberay"]}}, {name: "crate-kuberay"}] @exact()
		}
	}
}

"argo: an Argo CD Application of the chart, skipping its CRDs, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "kuberay-operator": properties: {
			objects: [{
				kind: "Application"
				spec: {
					source: {repoURL: _repo, chart: "kuberay-operator", targetRevision: "1.8.0", helm: {skipCrds: true, values: =~"tag: v1.8.0"}}
					destination: namespace: "ray-system"
				}
			}] @exact()
		}
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"chartInstall false ships the definitions and the tree rules alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: {
			"crate-kuberay": _crateDefs
			"kuberay-topology": type: "k8s-objects"
			"kuberay-operator"?:             _|_
			"kuberay-operator-crds-access"?: _|_
		}
		application: spec: workflow: {
			steps: [{name: "deploy-hub"}, {name: "crate-kuberay", type: "apply-component"}] @exact()
		}
		plan: scenarios: "kuberay-chart": false
	}
}

"the chart is refused below Kubernetes 1.33": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.32.4"}
	expect: error: =~"Kubernetes >=1\\.33\\.0; the cluster is v1\\.32\\.4"
}

"chartInstall false installs the definitions alone below Kubernetes 1.33": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.32.4"}
	expect: plan: scenarios: "kuberay-chart": false
}

"ships its check step hidden, applied ahead of the Application": test.#AddonRender & {
	addon: ".."
	expect: definitions: WorkflowStepDefinition: "kuberay-check": metadata: labels: "custom.definition.oam.dev/ui-hidden": "true"
}

"an upgrade takes the operator forward, from 1.7.3 to 1.8.0": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "1.7.3"
	expect: components: "kuberay-operator": properties: chart: version: "1.8.0"
}

// vela def test applies no upgrades: rules (kubevela#7969): the refused downgrade is proved on k3d.
