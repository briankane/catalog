import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// secrets-store/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-secrets-store"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["class"]
					TraitDefinition: ["volume"]
				} for n in names {
					kind: k
					metadata: name: "secrets-store-v1alpha1-\(n)"
					spec: {crate: "secrets-store", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_driverRepo: "https://kubernetes-sigs.github.io/secrets-store-csi-driver/charts"
_openbaoRepo: "https://openbao.github.io/openbao-helm"
_azureRepo: "https://azure.github.io/secrets-store-csi-driver-provider-azure/charts"
_awsRepo: "https://aws.github.io/secrets-store-csi-driver-provider-aws"

// The Job applying the driver's two CRDs, before every chart, on every install and upgrade to a new driver.
_crdsJob: {
	name: =~"^secrets-store-csi-driver-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["secrets-store-csi-driver-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "secrets-store-csi-driver-addon"}] @exact()
	}
}

_crdURLs: {
	_v: *"1.6.2" | string
	_u: *"https://github.com/kubernetes-sigs/secrets-store-csi-driver/releases/download" | string
	out: _crdsJob & {properties: env: [_, {value: "\(_u)/v\(_v)/secrets-store.csi.x-k8s.io_secretproviderclasses.yaml \(_u)/v\(_v)/secrets-store.csi.x-k8s.io_secretproviderclasspodstatuses.yaml"}, _]}
}

// The driver chart's components, with a provider or without.
_driver: {
	type: "helmchart"
	dependsOn: [=~"^secrets-store-csi-driver-crds-[0-9a-f]{10}$"] @exact()
	properties: {
		chart: {source: "secrets-store-csi-driver", repoURL: _driverRepo, version: "1.6.2"}
		release: {name: "secrets-store-csi-driver", namespace: "kube-system"}
		options: includeCRDs: false
	}
}

"installs the driver chart 1.6.2 into kube-system, without its CRDs or its CRD hooks, after a Job applies them": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "secrets-store-csi-driver": _driver & {
			properties: values: {
				linux: {
					crds: {enabled: false} @exact()
					kubeletRootDir: "/var/lib/kubelet"
					image?:              _|_
					registrarImage?:     _|_
					livenessProbeImage?: _|_
					driver?:             _|_
					nodeSelector?:       _|_
					tolerations?:        _|_
					affinity?:           _|_
					priorityClassName?:  _|_
				} @exact()
				rbac: {install: true} @exact()
				syncSecret: {enabled: false} @exact()
				enableSecretRotation:  false
				rotationPollInterval?: _|_
				tokenRequests: []
				imagePullSecrets?: _|_
				fullnameOverride?: _|_
			} @exact()
		}
		components: "openbao-csi-provider"?:                  _|_
		components: "csi-secrets-store-provider-azure"?:      _|_
		components: "secrets-store-csi-driver-provider-aws"?: _|_
		components: "secrets-store-csi-driver-metrics"?:      _|_
		components: "crate-secrets-store":                    _crateDefs
		application: spec: {
			components: [_crdURLs.out] @contains()
			policies: [
				{type: "topology", name: "deploy-secrets-store-csi-driver", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "secrets-store-csi-driver-crds-clean-up", type: "garbage-collect"},
			] @contains()
		}
	}
}

// kube-system is there already: the charts install into it and nothing makes or deletes it.
"renders no Namespace": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [{type: "k8s-objects", properties: objects: [{kind: "Namespace"}]}] @contains() @not()
}

"names both CRDs for the owners check": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{
		name: "install-owners"
		properties: crdNames: ["secretproviderclasses.secrets-store.csi.x-k8s.io", "secretproviderclasspodstatuses.secrets-store.csi.x-k8s.io"] @exact()
	}, ...]
}

"chartInstall false installs the definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, providers: {openbao: {}, azure: {}, aws: {}}, monitoring: true}
	expect: {
		components: "crate-secrets-store":                    _crateDefs
		components: "secrets-store-csi-driver"?:              _|_
		components: "openbao-csi-provider"?:                  _|_
		components: "csi-secrets-store-provider-azure"?:      _|_
		components: "secrets-store-csi-driver-provider-aws"?: _|_
		components: "secrets-store-csi-driver-metrics"?:      _|_
		application: spec: components: [{type: "task"}] @contains() @not()
	}
}

// --- version ---

"version takes another exact driver, and the CRDs follow it": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.6.1"
	expect: {
		components: "secrets-store-csi-driver": properties: chart: version: "1.6.1"
		application: spec: components: [(_crdURLs & {_v: "1.6.1"}).out] @contains()
	}
}

"refuses a range, since the Job applies one release's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "^1.6.0"
	expect: error: =~"version \\^1.6.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses a driver older than 1.6.0, where rotation still ran as a controller": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.5.6"
	expect: error: =~"version 1.5.6 is older than 1.6.0, the oldest this addon supports"
}

"refuses a driver major the addon has no definitions for": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.0.0"
	expect: error: =~"version 2.0.0 is major 2: this addon has definitions for major 1"
}

"crdsURL moves the CRD manifests to a mirror": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/sscsi/"
	expect: application: spec: components: [(_crdURLs & {_u: "https://mirror.example.com/sscsi"}).out] @contains()
}

// --- providers ---

"providers.openbao installs OpenBao's chart with only its CSI provider, from OpenBao's repository": test.#AddonRender & {
	addon: ".."
	parameter: providers: openbao: {}
	expect: components: "openbao-csi-provider": {
		type: "helmchart"
		dependsOn: [=~"^secrets-store-csi-driver-crds-[0-9a-f]{10}$"] @exact()
		properties: {
			chart: {source: "openbao", repoURL: _openbaoRepo, version: "0.30.8"}
			release: {name: "openbao-csi-provider", namespace: "kube-system"}
			options: includeCRDs: false
			values: {
				fullnameOverride: "openbao"
				global: {externalBaoAddr: "http://openbao.openbao.svc:8200"} @exact()
				server: {enabled: false, serviceAccount: create: false, authDelegator: enabled: false} @exact()
				injector: {enabled: false} @exact()
				csi: {
					enabled: true
					daemonSet: {kubeletRootDir: "/var/lib/kubelet"} @exact()
					// It goes wherever the driver does, which tolerates every taint.
					pod: {tolerations: [{operator: "Exists"}]} @exact()
					image?:             _|_
					priorityClassName?: _|_
				} @exact()
			} @exact()
		}
	}
}

"providers.openbao.address points the provider at another OpenBao": test.#AddonRender & {
	addon: ".."
	parameter: providers: openbao: address: "https://bao.example.com:8200"
	expect: components: "openbao-csi-provider": properties: values: global: externalBaoAddr: "https://bao.example.com:8200"
}

"providers.openbao alone asks the driver for no tokens: OpenBao's provider makes its own": test.#AddonRender & {
	addon: ".."
	parameter: providers: openbao: {}
	expect: components: "secrets-store-csi-driver": properties: values: tokenRequests: []
}

"providers.azure installs the Azure provider without the driver it bundles, and has the driver pass it Azure's tokens": test.#AddonRender & {
	addon: ".."
	parameter: providers: azure: {}
	expect: components: {
		"csi-secrets-store-provider-azure": {
			type: "helmchart"
			properties: {
				chart: {source: "csi-secrets-store-provider-azure", repoURL: _azureRepo, version: "1.8.2"}
				release: {name: "csi-secrets-store-provider-azure", namespace: "kube-system"}
				values: {
					"secrets-store-csi-driver": {install: false} @exact()
					linux: {kubeletRootDir: "/var/lib/kubelet"} @exact()
				} @exact()
			}
		}
		"secrets-store-csi-driver": properties: values: tokenRequests: [{audience: "api://AzureADTokenExchange"}, {audience: "api://AKSIdentityBinding"}] @exact()
	}
}

"providers.aws installs the AWS provider without the driver it bundles, tolerating what the driver does": test.#AddonRender & {
	addon: ".."
	parameter: providers: aws: {}
	expect: components: {
		"secrets-store-csi-driver-provider-aws": {
			type: "helmchart"
			properties: {
				chart: {source: "secrets-store-csi-driver-provider-aws", repoURL: _awsRepo, version: "3.2.0"}
				release: {name: "secrets-store-csi-driver-provider-aws", namespace: "kube-system"}
				values: {
					"secrets-store-csi-driver": {install: false} @exact()
					kubeletPath: "/var/lib/kubelet"
					tolerations: [{operator: "Exists"}]
				} @exact()
			}
		}
		"secrets-store-csi-driver": properties: values: tokenRequests: [{audience: "sts.amazonaws.com"}, {audience: "pods.eks.amazonaws.com"}] @exact()
	}
}

"providers.aws.region sets the provider's region": test.#AddonRender & {
	addon: ".."
	parameter: providers: aws: region: "eu-west-1"
	expect: components: "secrets-store-csi-driver-provider-aws": properties: values: awsRegion: "eu-west-1"
}

"all three providers install side by side, the driver passing each the tokens it needs": test.#AddonRender & {
	addon: ".."
	parameter: providers: {openbao: {}, azure: {}, aws: {}}
	expect: components: {
		"openbao-csi-provider": type:                  "helmchart"
		"csi-secrets-store-provider-azure": type:      "helmchart"
		"secrets-store-csi-driver-provider-aws": type: "helmchart"
		"secrets-store-csi-driver": properties: values: tokenRequests: [
			{audience: "api://AzureADTokenExchange"},
			{audience: "api://AKSIdentityBinding"},
			{audience: "sts.amazonaws.com"},
			{audience: "pods.eks.amazonaws.com"},
		] @exact()
	}
}

"each provider takes its own chart version": test.#AddonRender & {
	addon: ".."
	parameter: providers: {openbao: version: "0.30.7", azure: version: "1.8.1", aws: version: "3.1.0"}
	expect: components: {
		"openbao-csi-provider": properties: chart: version:                  "0.30.7"
		"csi-secrets-store-provider-azure": properties: chart: version:      "1.8.1"
		"secrets-store-csi-driver-provider-aws": properties: chart: version: "3.1.0"
		"secrets-store-csi-driver": properties: chart: version:              "1.6.2"
	}
}

"refuses an OpenBao chart older than 0.30.0": test.#AddonRender & {
	addon: ".."
	parameter: providers: openbao: version: "0.29.3"
	expect: error: =~"providers.openbao.version 0.29.3 is older than 0.30.0, the oldest OpenBao chart this addon supports"
}

"refuses an Azure provider chart from another major": test.#AddonRender & {
	addon: ".."
	parameter: providers: azure: version: "2.0.0"
	expect: error: =~"providers.azure.version 2.0.0 is not a 1.x chart at 1.8.0 or later, which this addon's values are for"
}

"refuses an AWS provider chart older than 3.0.0": test.#AddonRender & {
	addon: ".."
	parameter: providers: aws: version: "2.1.0"
	expect: error: =~"providers.aws.version 2.1.0 is not a 3.x chart at 3.0.0 or later, which this addon's values are for"
}

"refuses a provider version range: each provider is pinned exactly": test.#AddonRender & {
	addon: ".."
	parameter: providers: openbao: version: "^0.30.0"
	expect: error: =~"providers.openbao.version \\^0.30.0 is not an exact version"
}

"with Flux, each chart's component holds its own repository's HelmRepository and its HelmRelease": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", providers: {openbao: {}, azure: {}, aws: {}}}
	expect: components: {
		"secrets-store-csi-driver": {
			type: "k8s-objects"
			properties: objects: [
				{kind: "HelmRepository", metadata: name: "secrets-store-csi-driver", spec: url: _driverRepo},
				{kind: "HelmRelease", metadata: name: "secrets-store-csi-driver", spec: {
					releaseName: "secrets-store-csi-driver"
					targetNamespace: "kube-system"
					chart: spec: {chart: "secrets-store-csi-driver", version: "1.6.2", sourceRef: name: "secrets-store-csi-driver"}
					install: crds: "Skip"
				}},
			] @exact()
		}
		"openbao-csi-provider": properties: objects: [
			{kind: "HelmRepository", metadata: name: "openbao-csi-provider", spec: url: _openbaoRepo},
			{kind: "HelmRelease", metadata: name: "openbao-csi-provider", spec: chart: spec: {chart: "openbao", version: "0.30.8", sourceRef: name: "openbao-csi-provider"}},
		] @exact()
		"csi-secrets-store-provider-azure": properties: objects: [
			{kind: "HelmRepository", metadata: name: "csi-secrets-store-provider-azure", spec: url: _azureRepo},
			{kind: "HelmRelease", metadata: name: "csi-secrets-store-provider-azure", spec: chart: spec: sourceRef: name: "csi-secrets-store-provider-azure"},
		] @exact()
		"secrets-store-csi-driver-provider-aws": properties: objects: [
			{kind: "HelmRepository", metadata: name: "secrets-store-csi-driver-provider-aws", spec: url: _awsRepo},
			{kind: "HelmRelease", metadata: name: "secrets-store-csi-driver-provider-aws", spec: chart: spec: sourceRef: name: "secrets-store-csi-driver-provider-aws"},
		] @exact()
	}
}

"with Argo CD, each chart's Application reads its own repository, in a component of its own": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", providers: {openbao: {}, aws: {}}}
	expect: components: {
		"secrets-store-csi-driver": {
			type: "k8s-objects"
			properties: objects: [
				{metadata: name: "secrets-store-csi-driver", spec: source: {repoURL: _driverRepo, chart: "secrets-store-csi-driver", targetRevision: "1.6.2", helm: skipCrds: true}},
			] @exact()
		}
		"openbao-csi-provider": properties: objects: [
			{metadata: name: "openbao-csi-provider", spec: source: {repoURL: _openbaoRepo, chart: "openbao", targetRevision: "0.30.8"}},
		] @exact()
		"secrets-store-csi-driver-provider-aws": properties: objects: [
			{metadata: name: "secrets-store-csi-driver-provider-aws", spec: source: {repoURL: _awsRepo, chart: "secrets-store-csi-driver-provider-aws", targetRevision: "3.2.0"}},
		] @exact()
	}
}

// --- driver parameters ---

"namespace moves every release": test.#AddonRender & {
	addon: ".."
	parameter: {namespace: "secrets-store", providers: openbao: {}}
	expect: components: {
		"secrets-store-csi-driver": properties: release: namespace: "secrets-store"
		"openbao-csi-provider": properties: release: namespace:     "secrets-store"
	}
}

"syncSecret lets the driver write Secrets": test.#AddonRender & {
	addon: ".."
	parameter: syncSecret: true
	expect: components: "secrets-store-csi-driver": properties: values: syncSecret: enabled: true
}

"rotation turns on the driver's rotation, at the interval given": test.#AddonRender & {
	addon: ".."
	parameter: {rotation: true, rotationInterval: "30s"}
	expect: components: "secrets-store-csi-driver": properties: values: {enableSecretRotation: true, rotationPollInterval: "30s"}
}

"rotation's interval defaults to two minutes": test.#AddonRender & {
	addon: ".."
	parameter: rotation: true
	expect: components: "secrets-store-csi-driver": properties: values: {enableSecretRotation: true, rotationPollInterval: "2m"}
}

"refuses a rotation interval that isn't a duration": test.#AddonRender & {
	addon: ".."
	parameter: {rotation: true, rotationInterval: "two minutes"}
	expect: error: =~"two minutes"
}

"monitoring adds a PodMonitor on the driver pods' metrics port": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "secrets-store-csi-driver-metrics": {
		type: "k8s-objects"
		dependsOn: ["secrets-store-csi-driver"] @exact()
		properties: objects: [{
			apiVersion: "monitoring.coreos.com/v1"
			kind:       "PodMonitor"
			metadata: {name: "secrets-store-csi-driver", namespace: "kube-system"}
			spec: {
				selector: matchLabels: {app: "secrets-store-csi-driver"} @exact()
				podMetricsEndpoints: [{port: "metrics"}] @exact()
			} @exact()
		}] @exact()
	}
}

"kubeletRootDir reaches the driver and every provider": test.#AddonRender & {
	addon: ".."
	parameter: {kubeletRootDir: "/var/snap/microk8s/common/var/lib/kubelet", providers: {openbao: {}, azure: {}, aws: {}}}
	expect: components: {
		"secrets-store-csi-driver": properties: values: linux: kubeletRootDir:         "/var/snap/microk8s/common/var/lib/kubelet"
		"openbao-csi-provider": properties: values: csi: daemonSet: kubeletRootDir:    "/var/snap/microk8s/common/var/lib/kubelet"
		"csi-secrets-store-provider-azure": properties: values: linux: kubeletRootDir: "/var/snap/microk8s/common/var/lib/kubelet"
		"secrets-store-csi-driver-provider-aws": properties: values: kubeletPath:      "/var/snap/microk8s/common/var/lib/kubelet"
	}
}

"refuses a kubeletRootDir that isn't an absolute path": test.#AddonRender & {
	addon: ".."
	parameter: kubeletRootDir: "var/lib/kubelet"
	expect: error: =~"var/lib/kubelet"
}

"resources reach the driver container alone": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "256Mi"}
	expect: components: "secrets-store-csi-driver": properties: values: linux: driver: resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "256Mi"} @exact()
}

_placed: {
	nodeSelector: {"kubernetes.io/os": "linux"}
	tolerations: [{key: "dedicated", operator: "Equal", value: "apps", effect: "NoSchedule"}]
	affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["apps"]}]}]
	priorityClassName: "system-node-critical"
}

"the Pods placement reaches the driver and every provider, so a provider runs wherever the driver does": test.#AddonRender & {
	addon: ".."
	parameter: _placed & {providers: {openbao: {}, azure: {}, aws: {}}}
	expect: components: {
		"secrets-store-csi-driver": properties: values: linux: {
			nodeSelector:      _placed.nodeSelector
			tolerations:       _placed.tolerations
			affinity:          _placed.affinity
			priorityClassName: "system-node-critical"
		}
		"openbao-csi-provider": properties: values: csi: {
			pod: {nodeSelector: _placed.nodeSelector, tolerations: _placed.tolerations, affinity: _placed.affinity} @exact()
			priorityClassName: "system-node-critical"
		}
		"csi-secrets-store-provider-azure": properties: values: linux: {
			nodeSelector:      _placed.nodeSelector
			tolerations:       _placed.tolerations
			affinity:          _placed.affinity
			priorityClassName: "system-node-critical"
		}
		"secrets-store-csi-driver-provider-aws": properties: values: {
			nodeSelector:      _placed.nodeSelector
			tolerations:       _placed.tolerations
			affinity:          _placed.affinity
			priorityClassName: "system-node-critical"
		}
	}
}

"imageRegistry moves every image to the mirror, keeping its path": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", providers: {openbao: {}, azure: {}, aws: {}}}
	expect: components: {
		"secrets-store-csi-driver": properties: values: linux: {
			image: {repository: "registry.example.com/csi-secrets-store/driver"} @exact()
			registrarImage: {repository: "registry.example.com/sig-storage/csi-node-driver-registrar"} @exact()
			livenessProbeImage: {repository: "registry.example.com/sig-storage/livenessprobe"} @exact()
		}
		"openbao-csi-provider": properties: values: csi: {
			image: {registry: "registry.example.com"} @exact()
			agent: {image: {registry: "registry.example.com"} @exact()} @exact()
		}
		"csi-secrets-store-provider-azure": properties: values: linux: image: {repository: "registry.example.com/oss/v2/azure/secrets-store/provider-azure"} @exact()
		"secrets-store-csi-driver-provider-aws": properties: values: image: {repository: "registry.example.com/aws-secrets-manager/secrets-store-csi-driver-provider-aws"} @exact()
	}
}

"imagePullSecrets reach every chart": test.#AddonRender & {
	addon: ".."
	parameter: {imagePullSecrets: ["mirror-pull"], providers: {openbao: {}, azure: {}, aws: {}}}
	expect: components: {
		"secrets-store-csi-driver": properties: values: imagePullSecrets: [{name: "mirror-pull"}]
		"openbao-csi-provider": properties: values: global: imagePullSecrets: [{name: "mirror-pull"}]
		"csi-secrets-store-provider-azure": properties: values: imagePullSecrets: [{name: "mirror-pull"}]
		"secrets-store-csi-driver-provider-aws": properties: values: imagePullSecrets: [{name: "mirror-pull"}]
	}
}

// --- the shared install ---

"values, keyed by chart, win over the parameters": test.#AddonRender & {
	addon: ".."
	parameter: {
		syncSecret: false
		providers: aws: {}
		values: {
			"secrets-store-csi-driver": {syncSecret: enabled: true, linux: kubeletRootDir: "/k"}
			"secrets-store-csi-driver-provider-aws": tolerations: []
		}
	}
	expect: components: {
		"secrets-store-csi-driver": properties: values: {syncSecret: enabled: true, linux: kubeletRootDir: "/k"}
		"secrets-store-csi-driver-provider-aws": properties: values: tolerations: []
	}
}

"refuses values keyed by anything but a chart it installs": test.#AddonRender & {
	addon: ".."
	parameter: values: syncSecret: enabled: true
	expect: error: =~"values is keyed by chart on this addon: syncSecret is not one of secrets-store-csi-driver"
}

"releaseName takes over a driver installed by hand, when it is the only chart": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "csi-secrets-store"
	expect: components: "secrets-store-csi-driver": properties: release: name: "csi-secrets-store"
}

"refuses releaseName beside a provider": test.#AddonRender & {
	addon: ".."
	parameter: {releaseName: "csi-secrets-store", providers: openbao: {}}
	expect: error: =~"releaseName names one release, and this addon installs 2 charts"
}

"clusters names the clusters the driver runs on": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["prod-eu", "prod-us"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-secrets-store-csi-driver", properties: {clusters: ["prod-eu", "prod-us"], clusterLabelSelector?: _|_}}] @contains()
}

"installWith flux needs the fluxcd addon 4.0.0 or later": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: plan: {scenarios: flux: true, dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()}
}

"installWith argo needs the argocd addon 1.0.0 or later": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: plan: {scenarios: argo: true, dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()}
}

"the default needs no other addon and installs no provider": test.#AddonRender & {
	addon: ".."
	expect: plan: {
		scenarios: {flux: false, argo: false, "openbao-provider": false, "azure-provider": false, "aws-provider": false}
		dependencies?: _|_
	}
}

"each provider is a scenario of its own, so the plan lists what installs": test.#AddonRender & {
	addon: ".."
	parameter: providers: {openbao: {}, aws: {}}
	expect: plan: scenarios: {"openbao-provider": true, "azure-provider": false, "aws-provider": true}
}

"no provider scenario holds with chartInstall false": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, providers: {openbao: {}, azure: {}, aws: {}}}
	expect: plan: scenarios: {"openbao-provider": false, "azure-provider": false, "aws-provider": false}
}

// --- upgrades ---

"an upgrade to the next driver patch is allowed": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "1.6.1"
	expect: components: "secrets-store-csi-driver": properties: chart: version: "1.6.2"
}

// A downgrade is refused by the upgrade rules, which vela addon upgrade checks against the chart repository: proven
// on k3d.
