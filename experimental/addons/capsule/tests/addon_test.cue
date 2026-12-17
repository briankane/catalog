import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// capsule/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-capsule"
	spec: components: [{
		properties: {
			objects: [
				for n in ["tenant", "namespace", "tenant-owner"] {
					kind: "ComponentDefinition"
					metadata: name: "capsule-v1alpha1-\(n)"
					spec: {crate: "capsule", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_chart: {source: "capsule", repoURL: "https://projectcapsule.github.io/charts", version: "0.16.0"}

"installs the capsule chart 0.16.0 into capsule-system without crds/, which the chart's own hook applies": test.#AddonRender & {
	addon: ".."
	expect: {
		components: capsule: {
			type:       "helmchart"
			dependsOn?: _|_
			properties: {
				chart: _chart
				release: {name: "capsule", namespace: "capsule-system"}
				options: includeCRDs: false
				values: {
					crds: install: true
					replicaCount: 1
					podDisruptionBudget: enabled:      false
					certManager: generateCertificates: false
					tls: {enableController: true, create: true}
					manager: {
						options: {
							createConfiguration: true
							users: [{kind: "Group", name: "projectcapsule.dev"}] @exact()
							administrators: [] @exact()
							forceTenantPrefix:       false
							protectedNamespaceRegex: ""
						}
						image?:     _|_
						resources?: _|_
					}
					proxy: {enabled: false} @exact()
					monitoring: serviceMonitor: enabled: false
					nodeSelector?:      _|_
					tolerations?:       _|_
					affinity?:          _|_
					priorityClassName?: _|_
					imagePullSecrets?:  _|_
					global?:            _|_
				}
			}
		}
		components: "crate-capsule": _crateDefs
		application: spec: {
			policies: [
				{type: "topology", name: "deploy-capsule", properties: {clusterLabelSelector: {}, clusters?: _|_}},
			] @contains()
		}
		plan: scenarios: {flux: false, argo: false, "cert-manager": false, proxy: false, "capsule-chart": true}
		plan: {
			dependencies?: _|_
		}
	}
}

"chartInstall false ships the definitions alone, for a cluster already running Capsule 0.16": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-capsule": _crateDefs
		components: capsule?:        _|_
		application: spec: {
			components: [{type: "helmchart"}] @contains() @not()
		}
		plan: scenarios: "capsule-chart": false
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["spoke-1"]
	expect: application: spec: {
		policies: [
			{type: "topology", name: "deploy-capsule", properties: {clusters: ["spoke-1"], clusterLabelSelector?: _|_}},
		] @contains()
	}
}

"a version range within one 0.x minor installs the newest chart in it": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.16.0"
	expect: components: capsule: properties: chart: version: "~0.16.0"
}

"refuses a chart older than 0.16.0, whose Tenant has no rules the definitions write": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.15.2"
	expect: error:      =~"version 0\\.15\\.2 is older than 0\\.16\\.0"
}

"refuses a range that would move to the next 0.x minor": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.16.0"
	expect: error:      =~"would move to the next 0\\.x minor"
}

"replicas reaches both controllers": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 3
	expect: components: capsule: properties: values: replicaCount: 3
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error:       =~"replicas"
}

"highAvailability adds the chart's PodDisruptionBudgets": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: capsule: properties: values: {replicaCount: 2, podDisruptionBudget: enabled: true}
}

"refuses highAvailability with one replica, where a budget would block every drain": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"certificates cert-manager hands the TLS Secret to cert-manager, and needs the cert-manager addon": test.#AddonRender & {
	addon: ".."
	parameter: {certificates: "cert-manager", proxy: enabled: true}
	expect: {
		components: capsule: properties: values: {
			certManager: generateCertificates: true
			tls: {enableController: false, create: false}
			proxy: {
				options: generateCertificates:     false
				certManager: generateCertificates: true
			}
		}
		plan: scenarios: "cert-manager": true
		plan: {
			dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"certificates capsule makes the proxy's own certificate too": test.#AddonRender & {
	addon: ".."
	parameter: proxy: enabled: true
	expect: components: capsule: properties: values: proxy: {
		enabled: true
		options: generateCertificates:     true
		certManager: generateCertificates: false
	}
}

"chartInstall false needs no cert-manager, whatever certificates says": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, certificates: "cert-manager"}
	expect: plan: scenarios: "cert-manager": false
}

"refuses a certificates choice the chart has no route for": test.#AddonRender & {
	addon: ".."
	parameter: certificates: "vault"
	expect: error:           =~"vault"
}

"users and administrators reach the CapsuleConfiguration": test.#AddonRender & {
	addon: ".."
	parameter: {
		users: [{name: "projectcapsule.dev"}, {kind: "Group", name: "kubevela:payments"}]
		administrators: [{kind: "User", name: "platform-admin"}]
	}
	expect: components: capsule: properties: values: manager: options: {
		users: [{kind: "Group", name: "projectcapsule.dev"}, {kind: "Group", name: "kubevela:payments"}] @exact()
		administrators: [{kind: "User", name: "platform-admin"}] @exact()
	}
}

"refuses a subject of a kind Capsule doesn't know": test.#AddonRender & {
	addon: ".."
	parameter: administrators: [{kind: "Robot", name: "r2"}]
	expect: error: =~"Robot"
}

"forceTenantPrefix and protectedNamespaceRegex reach the CapsuleConfiguration": test.#AddonRender & {
	addon: ".."
	parameter: {forceTenantPrefix: true, protectedNamespaceRegex: "^(kube|vela)-.*"}
	expect: components: capsule: properties: values: manager: options: {forceTenantPrefix: true, protectedNamespaceRegex: "^(kube|vela)-.*"}
}

"proxy turns on the bundled capsule-proxy, with its service type and an ingress": test.#AddonRender & {
	addon: ".."
	parameter: proxy: {enabled: true, serviceType: "NodePort", ingressHost: "capsule.example.com", ingressClassName: "nginx"}
	expect: {
		components: capsule: properties: values: proxy: {
			enabled: true
			service: type: "NodePort"
			ingress: {enabled: true, className: "nginx", hosts: [{host: "capsule.example.com", paths: ["/"]}] @exact()}
		}
		plan: scenarios: proxy: true
	}
}

"proxy without an ingress host makes no ingress": test.#AddonRender & {
	addon: ".."
	parameter: proxy: enabled: true
	expect: components: capsule: properties: values: proxy: {service: type: "ClusterIP", ingress?: _|_}
}

"monitoring adds both ServiceMonitors": test.#AddonRender & {
	addon: ".."
	parameter: {monitoring: true, proxy: enabled: true}
	expect: components: capsule: properties: values: {
		monitoring: serviceMonitor: enabled: true
		proxy: serviceMonitor: enabled:      true
	}
}

"resources reach the controllers and the proxy": test.#AddonRender & {
	addon: ".."
	parameter: {resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}, proxy: enabled: true}
	expect: components: capsule: properties: values: {
		manager: {
			resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"} @exact()
		}
		proxy: {
			resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"} @exact()
		}
	}
}

"pod placement reaches the controllers, the hook Jobs and the proxy": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		priorityClassName: "system-cluster-critical"
		proxy: enabled: true
	}
	_placement: {
		nodeSelector: {pool: "system"} @exact()
		tolerations: [{key: "dedicated", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: capsule: properties: values: _placement & {
		global: jobs: kubectl: _placement
		proxy: _placement
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "capsule"}]
	expect: error: =~"topologyKey"
}

"imageRegistry and imagePullSecrets reach every image Capsule pulls": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["pull-creds"], proxy: enabled: true}
	expect: components: capsule: properties: values: {
		manager: image: registry: "registry.example.com"
		global: jobs: kubectl: {image: registry: "registry.example.com", imagePullSecrets: [{name: "pull-creds"}] @exact()}
		imagePullSecrets: [{name: "pull-creds"}] @exact()
		proxy: {image: registry: "registry.example.com", imagePullSecrets: [{name: "pull-creds"}] @exact()}
	}
}

"values, keyed by the chart, win over a parameter": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: capsule: {replicaCount: 4, manager: options: logLevel: "debug"}}
	expect: components: capsule: properties: values: {replicaCount: 4, manager: options: {logLevel: "debug", createConfiguration: true}}
}

"refuses values not keyed by the chart, naming it": test.#AddonRender & {
	addon: ".."
	parameter: values: replicaCount: 4
	expect: error: =~"values is keyed by chart on this addon: replicaCount is not one of capsule"
}

"refuses values that turn off the CRD hook, the only thing applying the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: values: capsule: crds: install: false
	expect: error: =~"crds\\.install"
}

"releaseName takes over a release of another name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "my-capsule"
	expect: components: capsule: properties: release: name: "my-capsule"
}

"flux: a HelmRelease that skips crds/, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: capsule: {
			type: "k8s-objects"
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: "https://projectcapsule.github.io/charts"
				}, {
					kind: "HelmRelease"
					metadata: name: "capsule"
					spec: {
						targetNamespace: "capsule-system"
						chart: spec: {chart: "capsule", version: "0.16.0"}
						install: crds: "Skip"
						upgrade: crds: "Skip"
						values: crds: install: true
					}
				}] @exact()
			}
		}
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
		plan: scenarios: flux: true
	}
}

"argo: an Argo CD Application that skips crds/, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: capsule: properties: {
			objects: [{
				kind: "Application"
				metadata: name: "capsule"
				spec: {
					source: {repoURL: "https://projectcapsule.github.io/charts", chart: "capsule", targetRevision: "0.16.0", helm: {skipCrds: true, values: =~"install: true"}}
					destination: namespace: "capsule-system"
				}
			}] @exact()
		}
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
		plan: scenarios: argo: true
	}
}
