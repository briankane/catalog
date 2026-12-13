import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// nvidia-gpu/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-nvidia-gpu"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["driver"]
					TraitDefinition: ["gpu", "gpu-claim"]
				} for n in names {
					kind: k
					metadata: name: "nvidia-gpu-v1alpha1-\(n)"
					spec: {crate: "nvidia-gpu", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_raw: "https://raw.githubusercontent.com/NVIDIA/gpu-operator"

// The CRD files the Job applies for a chart version: the operator's own, then Node Feature Discovery's.
_crds: {
	_v: string
	_base: "\(_raw)/\(_v)/deployments/gpu-operator"
	l263: "\(_base)/crds/nvidia.com_clusterpolicies.yaml \(_base)/crds/nvidia.com_nvidiadrivers.yaml \(_base)/charts/node-feature-discovery/crds/nfd-api-crds.yaml"
	l267: "\(_base)/crds/nvidia.com_clusterpolicies.yaml \(_base)/crds/nvidia.com_nvidiadrivers.yaml \(_base)/crds/nvidia.com_gpuclusters.yaml \(_base)/crds/resource.nvidia.com_computedomains.yaml \(_base)/crds/resource.nvidia.com_computedomaincliques.yaml \(_base)/charts/node-feature-discovery/crds/nfd-api-crds.yaml"
	l267NoNFD: "\(_base)/crds/nvidia.com_clusterpolicies.yaml \(_base)/crds/nvidia.com_nvidiadrivers.yaml \(_base)/crds/nvidia.com_gpuclusters.yaml \(_base)/crds/resource.nvidia.com_computedomains.yaml \(_base)/crds/resource.nvidia.com_computedomaincliques.yaml"
}

// The Job applying the CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^gpu-operator-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["gpu-operator-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "gpu-operator-addon"}] @exact()
	}
	traits: [{type: "service-account", properties: name: "gpu-operator-crds"}, {type: "json-patch"}]
}

// Every image repository in the chart, as nvcr.io keeps it, by its values key.
_repos: {
	validator:                   "nvidia"
	operator:                    "nvidia"
	driver:                      "nvidia"
	"driver.manager":            "nvidia/cloud-native"
	toolkit:                     "nvidia/k8s"
	devicePlugin:                "nvidia"
	dcgm:                        "nvidia/cloud-native"
	dcgmExporter:                "nvidia/k8s"
	gfd:                         "nvidia"
	migManager:                  "nvidia/cloud-native"
	nodeStatusExporter:          "nvidia"
	gds:                         "nvidia/cloud-native"
	gdrcopy:                     "nvidia/cloud-native"
	"vgpuManager.driverManager": "nvidia/cloud-native"
	vgpuDeviceManager:           "nvidia/cloud-native"
	vfioManager:                 "nvidia/cloud-native"
	"vfioManager.driverManager": "nvidia/cloud-native"
	sandboxDevicePlugin:         "nvidia"
	kataSandboxDevicePlugin:     "nvidia/cloud-native"
	ccManager:                   "nvidia/cloud-native"
	draDriver:                   "nvidia"
}

// Every operand that takes pull secrets, by its values key.
_pullSecretKeys: ["validator", "operator", "driver", "toolkit", "devicePlugin", "dcgm", "dcgmExporter", "gfd", "migManager", "nodeStatusExporter", "gds", "gdrcopy", "vgpuManager", "vgpuDeviceManager", "vfioManager", "kataManager", "sandboxDevicePlugin", "kataSandboxDevicePlugin", "ccManager", "draDriver"]

"installs the GPU Operator v26.7.3 into gpu-operator, without its CRDs, after a Job applies them": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "gpu-operator": {
			type: "helmchart"
			dependsOn: [=~"^gpu-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "gpu-operator", repoURL: "https://helm.ngc.nvidia.com/nvidia", version: "v26.7.3"}
				release: {name: "gpu-operator", namespace: "gpu-operator"}
				options: includeCRDs: false
				values: {
					psa: enabled: true
					nfd: enabled: true
					mig: strategy: "single"
					clusterPolicy: deployCR: true
					gpuCluster: deployCR:    false
					operator: {
						upgradeCRD:         false
						cleanupCRD:         false
						resources?:         _|_
						nodeSelector?:      _|_
						tolerations?:       _|_
						affinity?:          _|_
						priorityClassName?: _|_
						repository?:        _|_
						imagePullSecrets?:  _|_
						metrics?:           _|_
					}
					driver: {
						enabled:          true
						nvidiaDriverCRD?: _|_
						version?:         _|_
					}
					toolkit: {enabled: true, env?: _|_}
					devicePlugin: {enabled: true, config?: _|_}
					dcgmExporter: serviceMonitor: enabled: false
					daemonsets?:   _|_
					extraObjects?: _|_
					"node-feature-discovery"?: _|_
				}
			}
		}
		components: "crate-nvidia-gpu": _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "v26.7.3"}).l267}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-gpu-operator", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "gpu-operator-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
			] @contains()
		}
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "gpu-operator-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "gpu-operator-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			subjects: [{kind: "ServiceAccount", name: "gpu-operator-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"the owners check reads the eight CRDs by name": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{
		properties: crdNames: [
			"clusterpolicies.nvidia.com",
			"nvidiadrivers.nvidia.com",
			"gpuclusters.nvidia.com",
			"computedomains.resource.nvidia.com",
			"computedomaincliques.resource.nvidia.com",
			"nodefeatures.nfd.k8s-sigs.io",
			"nodefeaturegroups.nfd.k8s-sigs.io",
			"nodefeaturerules.nfd.k8s-sigs.io",
		] @exact()
	}] @contains()
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/gpu-operator/"
	expect: application: spec: {
		components: [_crdsJob & {
			properties: env: [_, {value: =~"^https://mirror\\.example\\.com/gpu-operator/v26\\.7\\.3/deployments/gpu-operator/crds/nvidia\\.com_clusterpolicies\\.yaml "}, _]
		}] @contains()
	}
}

"a 26.3 chart applies its line's CRDs, which have no GPUCluster or ComputeDomain": test.#AddonRender & {
	addon: ".."
	parameter: version: "v26.3.3"
	expect: {
		components: "gpu-operator": properties: chart: version: "v26.3.3"
		application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "v26.3.3"}).l263}, _]}] @contains()
	}
}

"a version written without its v still downloads the tagged CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "26.7.3"
	expect: application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "v26.7.3"}).l267}, _]}] @contains()
}

"refuses a chart older than v26.3.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "v26.2.0"
	expect: error:      =~"version v26\\.2\\.0 is older than v26\\.3\\.0"
}

"refuses a line the addon doesn't know the CRDs of": test.#AddonRender & {
	addon: ".."
	parameter: version: "v26.11.0"
	expect: error:      =~"version v26\\.11\\.0 is on the 26\\.11 line, whose CRDs this addon doesn't know: it knows 26\\.3 and 26\\.7"
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~v26.7.0"}
	expect: error: =~"is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"allocation dra deploys a GPUCluster in place of the ClusterPolicy, with drivers through NVIDIADriver": test.#AddonRender & {
	addon: ".."
	parameter: {allocation: "dra", installWith: "flux"}
	facts: {vela: "v1.12.0", kubernetes: "v1.35.0"}
	expect: {
		components: "gpu-operator": properties: objects: [_, {
			kind: "HelmRelease"
			spec: values: {
				clusterPolicy: deployCR: false
				gpuCluster: deployCR:    true
				driver: {enabled: true, nvidiaDriverCRD: enabled: true}
			}
		}]
		plan: scenarios: dra: true
	}
}

"allocation dra with preinstalled drivers needs no NVIDIADriver": test.#AddonRender & {
	addon: ".."
	parameter: {allocation: "dra", driver: "preinstalled", installWith: "flux"}
	expect: components: "gpu-operator": properties: objects: [_, {
		kind: "HelmRelease"
		spec: values: {
			gpuCluster: deployCR: true
			driver: {enabled: false, nvidiaDriverCRD?: _|_}
		}
	}]
}

"refuses allocation dra on the vela installer, whose dry run can't see the DRA API": test.#AddonRender & {
	addon: ".."
	parameter: allocation: "dra"
	expect: error: =~"allocation dra needs installWith flux or argo: KubeVela's helmchart checks the chart in a dry run that doesn't see the cluster's DRA API, which the chart refuses to render without"
}

"refuses allocation dra below Kubernetes 1.34.2, naming the cluster's": test.#AddonRender & {
	addon: ".."
	parameter: {allocation: "dra", installWith: "argo"}
	facts: {vela: "v1.12.0", kubernetes: "v1.34.1"}
	expect: error: =~"allocation dra needs Kubernetes 1\\.34\\.2 or later; the cluster is 1\\.34\\.1"
}

"refuses allocation dra on a 26.3 chart, which has no GPUCluster": test.#AddonRender & {
	addon: ".."
	parameter: {allocation: "dra", version: "v26.3.3", installWith: "argo"}
	expect: error: =~"allocation dra needs chart v26\\.7\\.0 or later"
}

"chartInstall false takes allocation dra on any cluster, as it installs no chart": test.#AddonRender & {
	addon: ".."
	parameter: {allocation: "dra", chartInstall: false}
	facts: {vela: "v1.12.0", kubernetes: "v1.33.6"}
	expect: components: "crate-nvidia-gpu": _crateDefs
}

"driver pools turns on the NVIDIADriver CRD, keeping the chart's default driver": test.#AddonRender & {
	addon: ".."
	parameter: driver: "pools"
	expect: components: "gpu-operator": properties: values: driver: {
		enabled: true
		nvidiaDriverCRD: {enabled: true} @exact()
	}
}

"driver preinstalled turns the driver container off": test.#AddonRender & {
	addon: ".."
	parameter: driver: "preinstalled"
	expect: components: "gpu-operator": properties: values: driver: {enabled: false, nvidiaDriverCRD?: _|_}
}

"driverVersion picks the driver the operator installs": test.#AddonRender & {
	addon: ".."
	parameter: driverVersion: "580.95.05"
	expect: components: "gpu-operator": properties: values: driver: version: "580.95.05"
}

"refuses driverVersion with drivers preinstalled": test.#AddonRender & {
	addon: ".."
	parameter: {driver: "preinstalled", driverVersion: "580.95.05"}
	expect: error: =~"driverVersion is the driver the operator installs: with driver preinstalled it installs none"
}

"toolkit false leaves the node image's toolkit alone": test.#AddonRender & {
	addon: ".."
	parameter: toolkit: false
	expect: components: "gpu-operator": properties: values: toolkit: enabled: false
}

"containerRuntime k3s points the toolkit at K3s's containerd socket": test.#AddonRender & {
	addon: ".."
	parameter: containerRuntime: "k3s"
	expect: components: "gpu-operator": properties: values: toolkit: env: [{name: "CONTAINERD_SOCKET", value: "/run/k3s/containerd/containerd.sock"}] @exact()
}

"devicePlugin false leaves the GPUs to another plugin": test.#AddonRender & {
	addon: ".."
	parameter: devicePlugin: false
	expect: components: "gpu-operator": properties: values: devicePlugin: enabled: false
}

"sharing time-slicing advertises each GPU as four, through the plugin's config": test.#AddonRender & {
	addon: ".."
	parameter: sharing: "time-slicing"
	expect: components: "gpu-operator": properties: values: devicePlugin: config: {
		create:  true
		name:    "nvidia-gpu-sharing"
		default: "shared"
		data: {shared: "version: v1\nflags:\n  migStrategy: single\nsharing:\n  timeSlicing:\n    resources:\n      - name: nvidia.com/gpu\n        replicas: 4\n"} @exact()
	} @exact()
}

"sharing mps, with sharedReplicas and the mixed MIG strategy": test.#AddonRender & {
	addon: ".."
	parameter: {sharing: "mps", sharedReplicas: 2, migStrategy: "mixed"}
	expect: components: "gpu-operator": properties: values: {
		mig: strategy: "mixed"
		devicePlugin: config: data: {shared: "version: v1\nflags:\n  migStrategy: mixed\nsharing:\n  mps:\n    resources:\n      - name: nvidia.com/gpu\n        replicas: 2\n"} @exact()
	}
}

"refuses sharedReplicas of one": test.#AddonRender & {
	addon: ".."
	parameter: {sharing: "mps", sharedReplicas: 1}
	expect: error: =~"sharedReplicas"
}

"refuses sharing with allocation dra": test.#AddonRender & {
	addon: ".."
	parameter: {allocation: "dra", sharing: "time-slicing", installWith: "argo"}
	expect: error: =~"sharing is set in NVIDIA's device plugin: it needs allocation device-plugin"
}

"refuses sharing with the device plugin off": test.#AddonRender & {
	addon: ".."
	parameter: {devicePlugin: false, sharing: "time-slicing"}
	expect: error: =~"sharing is set in NVIDIA's device plugin: it needs devicePlugin on"
}

"nodeFeatureDiscovery false drops NFD and leaves its CRDs to the one already running": test.#AddonRender & {
	addon: ".."
	parameter: nodeFeatureDiscovery: false
	expect: {
		components: "gpu-operator": properties: values: nfd: enabled: false
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "v26.7.3"}).l267NoNFD}, _]}] @contains()
			workflow: steps: [{properties: crdNames: ["clusterpolicies.nvidia.com", "nvidiadrivers.nvidia.com", "gpuclusters.nvidia.com", "computedomains.resource.nvidia.com", "computedomaincliques.resource.nvidia.com"] @exact()}] @contains()
		}
	}
}

"monitoring turns on the DCGM exporter's and the operator's ServiceMonitors": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "gpu-operator": properties: values: {
		dcgmExporter: serviceMonitor: enabled: true
		operator: metrics: serviceMonitor: enabled: true
	}
}

"dashboards ships NVIDIA's DCGM dashboard for the grafana addon": test.#AddonRender & {
	addon: ".."
	parameter: dashboards: true
	expect: components: "gpu-operator": properties: values: extraObjects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name: "nvidia-dcgm-exporter-dashboard"
			labels: {grafana_dashboard: "1"} @exact()
			annotations: {grafana_folder: "NVIDIA"} @exact()
		}
		// Helm runs extraObjects through tpl, so the JSON's own template braces are escaped.
		data: "nvidia-dcgm-exporter.json": =~#""title": "NVIDIA DCGM Exporter Dashboard""# & =~#"GPU \{\{"\{\{"\}\}gpu\}\}"#
	}] @exact()
}

"gpuNodeTolerations replace the tolerations of the operator's pods on GPU nodes": test.#AddonRender & {
	addon: ".."
	parameter: gpuNodeTolerations: [{key: "gpu", operator: "Exists", effect: "NoSchedule"}]
	expect: components: "gpu-operator": properties: values: daemonsets: tolerations: [{key: "gpu", operator: "Exists", effect: "NoSchedule"}] @exact()
}

"resources and pod settings reach the operator alone": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "500m", memory: "256Mi"}
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["platform"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "gpu-operator": properties: values: {
		operator: {
			resources: requests: {cpu: "500m", memory: "256Mi"}
			nodeSelector: pool: "platform"
			tolerations: [{key: "platform", operator: "Exists"}]
			affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["platform"]}]}]
			priorityClassName: "system-cluster-critical"
		}
		daemonsets?: _|_
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "x"}]
	expect: error: =~"topologyKey"
}

"imageRegistry moves every image, keeping its path": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com/"
	expect: components: "gpu-operator": properties: values: {
		for k, p in _repos if !(k =~ "\\.") {(k): repository: "registry.example.com/\(p)"}
		// Keys with a dot are nested.
		driver: manager: repository:              "registry.example.com/nvidia/cloud-native"
		vgpuManager: driverManager: repository:   "registry.example.com/nvidia/cloud-native"
		vfioManager: driverManager: repository:   "registry.example.com/nvidia/cloud-native"
		"node-feature-discovery": image: repository: "registry.example.com/nfd/node-feature-discovery"
	}
}

"imagePullSecrets reach the operator, every operand and NFD": test.#AddonRender & {
	addon: ".."
	parameter: imagePullSecrets: ["ngc-creds"]
	expect: components: "gpu-operator": properties: values: {
		for k in _pullSecretKeys {(k): imagePullSecrets: ["ngc-creds"] @exact()}
		"node-feature-discovery": imagePullSecrets: [{name: "ngc-creds"}] @exact()
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {toolkit: false, values: toolkit: enabled: true}
	expect: components: "gpu-operator": properties: values: toolkit: enabled: true
}

"values reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: values: cdi: nriPluginEnabled: true
	expect: components: "gpu-operator": properties: values: {cdi: nriPluginEnabled: true, psa: enabled: true}
}

"flux: a HelmRelease that skips the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "gpu-operator": {
			type: "k8s-objects"
			dependsOn: [=~"^gpu-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: "https://helm.ngc.nvidia.com/nvidia"
				}, {
					kind: "HelmRelease"
					metadata: name: "gpu-operator"
					spec: {
						targetNamespace: "gpu-operator"
						chart: spec: {chart: "gpu-operator", version: "v26.7.3"}
						install: crds: "Skip"
						upgrade: crds: "Skip"
						values: operator: upgradeCRD: false
					}
				}] @exact()
			}
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application that skips the CRDs, after the Job, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "gpu-operator": {
			dependsOn: [=~"^gpu-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				objects: [{
					kind: "Application"
					metadata: name: "gpu-operator"
					spec: {
						source: {repoURL: "https://helm.ngc.nvidia.com/nvidia", chart: "gpu-operator", targetRevision: "v26.7.3", helm: {skipCrds: true, values: =~"upgradeCRD: false"}}
						destination: namespace: "gpu-operator"
					}
				}] @exact()
			}
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-nvidia-gpu": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "gpu-operator-crds-clean-up"}] @contains() @not()
		}
		components: "gpu-operator-crds-access"?: _|_
		components: "gpu-operator"?:             _|_
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-gpu-operator", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
	}
}

"refuses Kubernetes below 1.33": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.32.9"}
	expect: error: =~"1\\.33\\.0"
}

// vela def test skips upgrade rules that compare a parameter (kubevela#7969), and this addon's version is one: these
// render the move, and the k3d run proves the rules refuse what they should.
"an upgrade within a line is allowed": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "v26.7.2"
	parameter: version:          "v26.7.3"
	expect: components: "gpu-operator": properties: chart: version: "v26.7.3"
}

"an upgrade from 26.3 to 26.7 is allowed": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "v26.3.3"
	parameter: version:          "v26.7.3"
	expect: components: "gpu-operator": properties: chart: version: "v26.7.3"
}

