import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// kyverno/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-kyverno"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["validating-policy", "image-policy"]
					TraitDefinition: ["policy-exception"]
				} for n in names {
					kind: k
					metadata: name: "kyverno-v1alpha1-\(n)"
					spec: {crate: "kyverno", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

// The 22 CRD files the Job applies for a Kyverno release.
_crds: {
	_v:   string
	_url: *"https://github.com/kyverno/kyverno/releases/download" | string
	out:  "\(_url)/v\(_v)/kyverno.io_cleanuppolicies.yaml \(_url)/v\(_v)/kyverno.io_clustercleanuppolicies.yaml \(_url)/v\(_v)/kyverno.io_clusterpolicies.yaml \(_url)/v\(_v)/kyverno.io_globalcontextentries.yaml \(_url)/v\(_v)/kyverno.io_policies.yaml \(_url)/v\(_v)/kyverno.io_policyexceptions.yaml \(_url)/v\(_v)/kyverno.io_updaterequests.yaml \(_url)/v\(_v)/policies.kyverno.io_deletingpolicies.yaml \(_url)/v\(_v)/policies.kyverno.io_generatingpolicies.yaml \(_url)/v\(_v)/policies.kyverno.io_imagevalidatingpolicies.yaml \(_url)/v\(_v)/policies.kyverno.io_mutatingpolicies.yaml \(_url)/v\(_v)/policies.kyverno.io_namespaceddeletingpolicies.yaml \(_url)/v\(_v)/policies.kyverno.io_namespacedgeneratingpolicies.yaml \(_url)/v\(_v)/policies.kyverno.io_namespacedimagevalidatingpolicies.yaml \(_url)/v\(_v)/policies.kyverno.io_namespacedmutatingpolicies.yaml \(_url)/v\(_v)/policies.kyverno.io_namespacedvalidatingpolicies.yaml \(_url)/v\(_v)/policies.kyverno.io_policyexceptions.yaml \(_url)/v\(_v)/policies.kyverno.io_validatingpolicies.yaml \(_url)/v\(_v)/reports.kyverno.io_clusterephemeralreports.yaml \(_url)/v\(_v)/reports.kyverno.io_ephemeralreports.yaml \(_url)/v\(_v)/wgpolicyk8s.io_clusterpolicyreports.yaml \(_url)/v\(_v)/wgpolicyk8s.io_policyreports.yaml"
}

// The Job applying Kyverno's CRDs, before the charts, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^kyverno-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["kyverno-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "kyverno-addon"}] @exact()
	}
}

// The webhook owner: Kyverno makes a ClusterRole named *:webhook, labelled for it, the owner of its webhook
// configurations, so the API server deletes them once the addon deletes it.
_owner: {
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: {
			name: "kyverno:webhook"
			labels: "app.kubernetes.io/component": "kyverno"
		}
		rules: [] @exact()
	}] @exact()
}

_controllers: ["admissionController", "backgroundController", "cleanupController", "reportsController"]

"installs the kyverno chart 3.10.0 into kyverno, without its CRDs, after a Job applies Kyverno 1.20.0's": test.#AddonRender & {
	addon: ".."
	expect: {
		components: kyverno: {
			type: "helmchart"
			dependsOn: [=~"^kyverno-crds-[0-9a-f]{10}$", "kyverno-webhook-owner"] @exact()
			properties: {
				chart: {source: "kyverno", repoURL: "https://kyverno.github.io/kyverno", version: "3.10.0"}
				release: {name: "kyverno", namespace: "kyverno"}
				options: includeCRDs: false
				values: {
					crds: install: false
					config: {
						webhooks: namespaceSelector: {matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "NotIn", values: ["kube-system", "vela-system"]}] @exact()} @exact()
						resourceFiltersIncludeNamespaces: ["vela-system"]
						resourceFiltersInclude: ["[ResourceTracker,*,*]"]
					}
					features: {
						policyExceptions: {enabled: false, namespace?: _|_} @exact()
					}
					global: {
						image?:             _|_
						imagePullSecrets?:  _|_
						nodeSelector?:      _|_
						tolerations?:       _|_
						priorityClassName?: _|_
					}
					for c in _controllers {
						"\(c)": {
							replicas: 1
							serviceMonitor: enabled: false
							nodeAffinity?:    _|_
							podAffinity?:     _|_
							podAntiAffinity?: _|_
						}
					}
					admissionController: container?: _|_
				}
			}
		}
		components: "kyverno-policies"?: _|_
		components: "kyverno-webhook-owner": _owner
		components: "crate-kyverno":         _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "1.20.0"}).out}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-kyverno", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "kyverno-crds-clean-up", type: "garbage-collect"},
				// The webhook owner goes after the charts.
				{name: "kyverno-keep-crds", type: "garbage-collect", properties: order: "dependency"},
			] @contains()
		}
		plan: scenarios: {"pod-security": false, "kyverno-chart": true}
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "kyverno-crds-access": properties: objects: [_, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"]}] @exact()
	}, _] @exact()
}

"crdsURL points the Job at a mirror of the releases": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/kyverno/"
	expect: application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "1.20.0", _url: "https://mirror.example.com/kyverno"}).out}, _]}] @contains()
}

// Chart 3.N.p carries Kyverno 1.(N+10).p, for every chart from 3.7.0 to 3.10.0.
_pairs: {
	"3.7.0": "1.17.0"
	"3.7.1": "1.17.1"
	"3.7.2": "1.17.2"
	"3.8.0": "1.18.0"
	"3.8.1": "1.18.1"
	"3.8.2": "1.18.2"
	"3.9.0": "1.19.0"
	"3.9.1": "1.19.1"
	"3.9.2": "1.19.2"
	"3.10.0": "1.20.0"
}

for c, a in _pairs {
	"chart \(c) applies Kyverno \(a)'s CRDs": test.#AddonRender & {
		addon: ".."
		parameter: version: c
		expect: {
			components: kyverno: properties: chart: version: c
			application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: a}).out}, _]}] @contains()
		}
	}
}

"refuses a chart older than 3.7.0, the first serving policies.kyverno.io/v1": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.6.4"
	expect: error:      =~"version 3\\.6\\.4 is older than 3\\.7\\.0"
}

"refuses a chart major other than 3": test.#AddonRender & {
	addon: ".."
	parameter: version: "4.0.0"
	expect: error:      =~"version 4\\.0\\.0 is major 4: this addon has definitions for major 3"
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~3.10.0"}
	expect: error: =~"version ~3\\.10\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "policy"
	expect: components: kyverno: properties: release: namespace: "policy"
}

"replicas reach all four controllers": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: kyverno: properties: values: {for c in _controllers {"\(c)": replicas: 3}}
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error:       =~"replicas"
}

"excludeNamespaces reach the webhooks and the resource filters, kube-system kept once": test.#AddonRender & {
	addon: ".."
	parameter: excludeNamespaces: ["kube-system", "vela-system", "monitoring"]
	expect: components: kyverno: properties: values: config: {
		webhooks: namespaceSelector: matchExpressions: [{values: ["kube-system", "vela-system", "monitoring"]}]
		resourceFiltersIncludeNamespaces: ["kube-system", "vela-system", "monitoring"]
	}
}

"excludeNamespaces empty leaves kube-system alone excluded": test.#AddonRender & {
	addon: ".."
	parameter: excludeNamespaces: []
	expect: components: kyverno: properties: values: config: {
		webhooks: namespaceSelector: matchExpressions: [{values: ["kube-system"]}]
		resourceFiltersIncludeNamespaces: []
		resourceFiltersInclude?:          _|_
	}
}

"excludeNamespaces without vela-system leaves KubeVela's ResourceTrackers to the policies too": test.#AddonRender & {
	addon: ".."
	parameter: excludeNamespaces: ["monitoring"]
	expect: components: kyverno: properties: values: config: resourceFiltersInclude?: _|_
}

"refuses a namespace name Kubernetes can't take": test.#AddonRender & {
	addon: ".."
	parameter: excludeNamespaces: ["Vela_System"]
	expect: error: =~"Vela_System"
}

"podSecurity installs kyverno-policies after kyverno, baseline and Audit by default": test.#AddonRender & {
	addon: ".."
	parameter: podSecurity: enabled: true
	expect: {
		components: "kyverno-policies": {
			type: "helmchart"
			dependsOn: [=~"^kyverno-crds-[0-9a-f]{10}$", "kyverno"] @exact()
			properties: {
				chart: {source: "kyverno-policies", repoURL: "https://kyverno.github.io/kyverno", version: "3.10.0"}
				release: {name: "kyverno-policies", namespace: "kyverno"}
				values: {
					podSecurityStandard:     "baseline"
					validationFailureAction: "Audit"
					vpolExclude: excludeNamespaces: ["vela-system"]
				}
			}
		}
		plan: scenarios: "pod-security": true
	}
}

"podSecurity restricted and Enforce": test.#AddonRender & {
	addon: ".."
	parameter: podSecurity: {enabled: true, level: "restricted", action: "Enforce"}
	expect: components: "kyverno-policies": properties: values: {podSecurityStandard: "restricted", validationFailureAction: "Enforce"}
}

"refuses a Pod Security level Kyverno doesn't ship": test.#AddonRender & {
	addon: ".."
	parameter: podSecurity: {enabled: true, level: "privileged"}
	expect: error: =~"privileged"
}

"policyExceptions turns exceptions on in every namespace by default": test.#AddonRender & {
	addon: ".."
	parameter: policyExceptions: true
	expect: components: kyverno: properties: values: features: policyExceptions: {enabled: true, namespace: "*"}
}

"exceptionNamespace narrows exceptions to one namespace": test.#AddonRender & {
	addon: ".."
	parameter: {policyExceptions: true, exceptionNamespace: "policy-exceptions"}
	expect: components: kyverno: properties: values: features: policyExceptions: {enabled: true, namespace: "policy-exceptions"}
}

"monitoring adds a ServiceMonitor for each controller": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: kyverno: properties: values: {for c in _controllers {"\(c)": serviceMonitor: enabled: true}}
}

"resources reach the admission controller alone": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"}
	expect: components: kyverno: properties: values: {
		admissionController: container: resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"}
		backgroundController: resources?: _|_
	}
}

"pod settings reach every controller and the hook Jobs": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		priorityClassName: "system-cluster-critical"
		affinity: {
			nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
			podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 50, podAffinityTerm: {topologyKey: "kubernetes.io/hostname", labelSelector: matchLabels: app: "kyverno"}}]
		}
	}
	expect: components: kyverno: properties: values: {
		global: {
			nodeSelector: pool: "system"
			tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
			priorityClassName: "system-cluster-critical"
		}
		for c in _controllers {
			"\(c)": {
				nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool"}]}]
				podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 50}]
				podAffinity?: _|_
			}
		}
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "kyverno"}]
	expect: error: =~"topologyKey"
}

"imageRegistry and imagePullSecrets reach every image": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["pull"]}
	expect: components: kyverno: properties: values: global: {
		image: registry: "registry.example.com"
		imagePullSecrets: [{name: "pull"}]
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 3, values: kyverno: admissionController: replicas: 5}
	expect: components: kyverno: properties: values: {
		admissionController: replicas:  5
		backgroundController: replicas: 3
	}
}

"values reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: values: kyverno: features: forceFailurePolicyIgnore: enabled: true
	expect: components: kyverno: properties: values: features: forceFailurePolicyIgnore: enabled: true
}

"values for kyverno-policies reach it with podSecurity on": test.#AddonRender & {
	addon: ".."
	parameter: {podSecurity: enabled: true, values: "kyverno-policies": podSecuritySeverity: "high"}
	expect: components: "kyverno-policies": properties: values: {podSecuritySeverity: "high", podSecurityStandard: "baseline"}
}

"refuses values for kyverno-policies with podSecurity off": test.#AddonRender & {
	addon: ".."
	parameter: values: "kyverno-policies": podSecuritySeverity: "high"
	expect: error: =~"values is keyed by chart on this addon: kyverno-policies is not one of kyverno"
}

"refuses releaseName with podSecurity on, which installs two charts": test.#AddonRender & {
	addon: ".."
	parameter: {podSecurity: enabled: true, releaseName: "my-kyverno"}
	expect: error: =~"releaseName names one release, and this addon installs 2 charts"
}

"releaseName takes over a release of another name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "my-kyverno"
	expect: components: kyverno: properties: release: name: "my-kyverno"
}

"flux: HelmReleases that skip the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", podSecurity: enabled: true}
	expect: {
		components: kyverno: {
			type: "k8s-objects"
			dependsOn: [=~"^kyverno-crds-[0-9a-f]{10}$", "kyverno-webhook-owner"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://kyverno.github.io/kyverno"
			}, {
				kind: "HelmRelease"
				metadata: name: "kyverno"
				spec: {
					targetNamespace: "kyverno"
					chart: spec: {chart: "kyverno", version: "3.10.0"}
					install: crds: "Skip"
					values: crds: install: false
				}
			}] @exact()
		}
		components: "kyverno-policies": {
			type: "k8s-objects"
			dependsOn: [=~"^kyverno-crds-[0-9a-f]{10}$", "kyverno"] @exact()
			properties: objects: [{
				kind: "HelmRelease"
				metadata: name: "kyverno-policies"
				spec: {
					chart: spec: {chart: "kyverno-policies", version: "3.10.0"}
					dependsOn: [{name: "kyverno"}]
				}
			}] @exact()
		}
		components: "kyverno-webhook-owner": _owner
		application: spec: components: [_crdsJob] @contains()
		application: spec: policies: [{name: "kyverno-gc-order", type: "garbage-collect", properties: {order: "dependency"} @exact()}] @contains()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application that skips the CRDs, after the Job, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: kyverno: {
			dependsOn: [=~"^kyverno-crds-[0-9a-f]{10}$", "kyverno-webhook-owner"] @exact()
			properties: objects: [{
				kind: "Application"
				metadata: name: "kyverno"
				spec: {
					source: {repoURL: "https://kyverno.github.io/kyverno", chart: "kyverno", targetRevision: "3.10.0", helm: {skipCrds: true, values: =~"install: false"}}
					destination: namespace: "kyverno"
				}
			}] @exact()
		}
		components: "kyverno-webhook-owner": _owner
		application: spec: policies: [{name: "kyverno-gc-order", type: "garbage-collect", properties: {order: "dependency"} @exact()}] @contains()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-kyverno": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "kyverno-crds-clean-up" | "kyverno-keep-crds" | "kyverno-gc-order"}] @contains() @not()
		}
		components: "kyverno-crds-access"?:   _|_
		components: kyverno?:                 _|_
		components: "kyverno-webhook-owner"?: _|_
		plan: scenarios: "kyverno-chart": false
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-kyverno", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
	}
}

"the chart is refused below Kubernetes 1.34": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.33.4"}
	expect: error: =~"Kubernetes >=1\\.34\\.0; the cluster is v1\\.33\\.4"
}

"chartInstall false installs the definitions alone below Kubernetes 1.34": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.33.4"}
	expect: plan: scenarios: "kyverno-chart": false
}
