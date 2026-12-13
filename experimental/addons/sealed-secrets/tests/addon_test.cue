import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's one definition, which Applications name as
// sealed-secrets/v1alpha1/secret.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-sealed-secrets"
	spec: components: [{
		properties: objects: [{
			kind: "ComponentDefinition"
			metadata: name: "sealed-secrets-v1alpha1-secret"
			spec: {crate: "sealed-secrets", apiVersion: "v1alpha1"}
		}] @exact()
	}]
}]

// The chart's own CRD file at a chart version's tag.
_crd: {
	_v:  string
	out: "https://raw.githubusercontent.com/bitnami/sealed-secrets/helm-v\(_v)/helm/sealed-secrets/crds/bitnami.com_sealedsecrets.yaml"
}

// The Job applying the SealedSecret CRD, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^sealed-secrets-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["sealed-secrets-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "sealed-secrets-addon"}] @exact()
	}
}

"installs the chart 2.22.0 into kube-system as sealed-secrets-controller, without its CRDs, after a Job applies them": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "sealed-secrets": {
			type: "helmchart"
			dependsOn: [=~"^sealed-secrets-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "sealed-secrets", repoURL: "https://bitnami.github.io/sealed-secrets", version: "2.22.0"}
				release: {name: "sealed-secrets", namespace: "kube-system"}
				options: includeCRDs: false
				values: {
					fullnameOverride: "sealed-secrets-controller"
					updateStatus:     true
					keyrenewperiod:   "720h"
					resources: {requests: {cpu: "10m", memory: "64Mi"}, limits: memory: "256Mi"} @exact()
					metrics: {
						serviceMonitor: enabled: false
						prometheusRule: enabled: false
					}
					image?:             _|_
					ingress?:           _|_
					nodeSelector?:      _|_
					tolerations?:       _|_
					affinity?:          _|_
					priorityClassName?: _|_
					namespace?:         _|_
				}
			}
		}
		components: "crate-sealed-secrets": _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_crd & {_v: "2.22.0"}).out}, _]}] @contains()
			// kube-system is never the addon's to make or delete.
			components: [{properties: objects: [{kind: "Namespace"}] @contains()}] @contains() @not()
			policies: [
				{type: "topology", name: "sealed-secrets-clusters", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "sealed-secrets-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
				{name: "sealed-secrets-keep-crds", type: "garbage-collect"},
			] @contains()
		}
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "sealed-secrets-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "sealed-secrets-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			subjects: [{kind: "ServiceAccount", name: "sealed-secrets-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/sealed-secrets/"
	expect: application: spec: components: [_crdsJob & {
		properties: env: [_, {value: "https://mirror.example.com/sealed-secrets/helm-v2.22.0/helm/sealed-secrets/crds/bitnami.com_sealedsecrets.yaml"}, _]
	}] @contains()
}

"an older chart applies its own release's CRD": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.19.0"
	expect: {
		components: "sealed-secrets": properties: chart: version: "2.19.0"
		application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crd & {_v: "2.19.0"}).out}, _]}] @contains()
	}
}

"refuses a chart older than 2.19.0, which has no PrometheusRule for monitoring": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.18.0"
	expect: error:      =~"version 2\\.18\\.0 is older than 2\\.19\\.0"
}

"refuses a range on any installer, since the CRD comes from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "^2.22.0"}
	expect: error: =~"version \\^2\\.22\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses chart 3, which the addon has no definitions for": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error:      =~"version 3\\.0\\.0 is major 3"
}

"namespace moves the release, and kubeseal then needs --controller-namespace": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "sealed-secrets"
	expect: components: "sealed-secrets": properties: {
		release: namespace: "sealed-secrets"
		values: fullnameOverride: "sealed-secrets-controller"
	}
}

"refuses a namespace Kubernetes can't take": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "Kube_System"
	expect: error:        =~"Kube_System"
}

"keyRenewPeriod 0 turns key renewal off": test.#AddonRender & {
	addon: ".."
	parameter: keyRenewPeriod: "0"
	expect: components: "sealed-secrets": properties: values: keyrenewperiod: "0"
}

"keyRenewPeriod 0 from the CLI, which arrives as a number, turns renewal off too": test.#AddonRender & {
	addon: ".."
	parameter: keyRenewPeriod: 0
	expect: components: "sealed-secrets": properties: values: keyrenewperiod: "0"
}

"keyRenewPeriod takes a Go duration": test.#AddonRender & {
	addon: ".."
	parameter: keyRenewPeriod: "2160h"
	expect: components: "sealed-secrets": properties: values: keyrenewperiod: "2160h"
}

"refuses a keyRenewPeriod the controller can't read": test.#AddonRender & {
	addon: ".."
	parameter: keyRenewPeriod: "30d"
	expect: error:             =~"30d"
}

"monitoring adds the ServiceMonitor and the chart's alert": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "sealed-secrets": properties: values: metrics: {
		serviceMonitor: enabled: true
		prometheusRule: enabled: true
	}
}

"resources replace the defaults whole": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "50m", memory: "128Mi"}, limits: {cpu: 1, memory: "512Mi"}}
	expect: components: "sealed-secrets": properties: values: resources: {requests: {cpu: "50m", memory: "128Mi"}, limits: {cpu: 1, memory: "512Mi"}} @exact()
}

"refuses a memory the API server can't read": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: memory: "64 MB"
	expect: error: =~"64 MB"
}

"pod settings reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: "kubernetes.io/os": "linux"
		tolerations: [{key: "dedicated", operator: "Equal", value: "platform", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["arm64"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "sealed-secrets": properties: values: {
		nodeSelector: {"kubernetes.io/os": "linux"} @exact()
		tolerations: [{key: "dedicated", operator: "Equal", value: "platform", effect: "NoSchedule"}] @exact()
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["arm64"]}]}]
		priorityClassName: "system-cluster-critical"
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "x"}]
	expect: error: =~"topologyKey"
}

"imageRegistry and imagePullSecrets reach the image": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: "sealed-secrets": properties: values: image: {
		registry: "registry.example.com"
		pullSecrets: [{name: "mirror-creds"}]
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {keyRenewPeriod: "0", values: keyrenewperiod: "168h"}
	expect: components: "sealed-secrets": properties: values: keyrenewperiod: "168h"
}

"values reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: values: {watchForSecrets: true, additionalNamespaces: ["shop"]}
	expect: components: "sealed-secrets": properties: values: {
		watchForSecrets: true
		additionalNamespaces: ["shop"]
		fullnameOverride: "sealed-secrets-controller"
	}
}

"flux: a HelmRelease that skips the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "sealed-secrets": {
			type: "k8s-objects"
			dependsOn: [=~"^sealed-secrets-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://bitnami.github.io/sealed-secrets"
			}, {
				kind: "HelmRelease"
				metadata: name: "sealed-secrets"
				spec: {
					targetNamespace: "kube-system"
					chart: spec: {chart: "sealed-secrets", version: "2.22.0"}
					install: crds: "Skip"
					upgrade: crds: "Skip"
					values: {fullnameOverride: "sealed-secrets-controller", keyrenewperiod: "720h"}
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application that skips the CRDs, after the Job, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "sealed-secrets": {
			dependsOn: [=~"^sealed-secrets-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "Application"
				metadata: name: "sealed-secrets"
				spec: {
					source: {repoURL: "https://bitnami.github.io/sealed-secrets", chart: "sealed-secrets", targetRevision: "2.22.0", helm: {skipCrds: true, values: =~"fullnameOverride: sealed-secrets-controller"}}
					destination: namespace: "kube-system"
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the definition alone, for a controller already running": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-sealed-secrets": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "sealed-secrets-crds-clean-up"}] @contains() @not()
		}
		components: "sealed-secrets-crds-access"?: _|_
		components: "sealed-secrets"?:             _|_
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "spoke"]
	expect: application: spec: policies: [{type: "topology", name: "sealed-secrets-clusters", properties: {clusters: ["local", "spoke"], clusterLabelSelector?: _|_}}] @contains()
}

"refused below Kubernetes 1.33, KubeVela 1.12's own floor": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.32.4"}
	expect: error: =~"1\\.33"
}

"deploys the chart to every cluster, and the resource tree rule to the hub": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "sealed-secrets-clusters"
			type: "topology"
			properties: clusterLabelSelector: {}
		}, {
			name: "sealed-secrets-hub"
			type: "topology"
			properties: clusters: ["local"]
		}, {
			name: "sealed-secrets-chart"
			type: "override"
			properties: selector: ["sealed-secrets", "sealed-secrets-crds-access", =~"^sealed-secrets-crds-[0-9a-f]{10}$"] @exact()
		}, {
			name: "sealed-secrets-tree"
			type: "override"
			properties: selector: ["sealed-secrets-topology"]
		}] @contains()
		workflow: steps: [{
			name: "install-owners"
			type: "sealed-secrets-install-check"
		}, {
			name: "deploy"
			type: "deploy"
			properties: policies: ["sealed-secrets-clusters", "sealed-secrets-chart"]
		}, {
			name: "deploy-hub"
			type: "deploy"
			properties: policies: ["sealed-secrets-hub", "sealed-secrets-tree"]
		}, {
			name: "crate-sealed-secrets"
			type: "apply-component"
		}]
	}
}

"the resource tree rule shows the Secret under its SealedSecret": test.#AddonRender & {
	addon: ".."
	expect: components: "sealed-secrets-topology": {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {
				name:      "sealed-secrets-topology"
				namespace: "vela-system"
				labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "json"}
			}
			data: rules: #"[{"parentResourceType":{"group":"bitnami.com","kind":"SealedSecret"},"childrenResourceType":[{"apiVersion":"v1","kind":"Secret"}]}]"#
		}] @exact()
	}
}

"clusters names where the chart goes, and the tree rule stays on the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["prod-east", "prod-west"]
	expect: application: spec: policies: [{
		name: "sealed-secrets-clusters"
		properties: {clusters: ["prod-east", "prod-west"], clusterLabelSelector?: _|_}
	}, {
		name: "sealed-secrets-hub"
		properties: clusters: ["local"]
	}] @contains()
}

"chartInstall false still ships the tree rule, to the hub": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "sealed-secrets-topology": type: "k8s-objects"
		application: spec: workflow: steps: [{name: "deploy-hub"}] @contains()
	}
}
