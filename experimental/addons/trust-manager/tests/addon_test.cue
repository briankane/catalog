import "vela/test"

_repo: "https://charts.jetstack.io"

// The crate's install: an Application holding the v1alpha1 line's two definitions, which Applications name as
// trust-manager/v1alpha1/bundle and trust-manager/v1alpha1/trust.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-trust-manager"
	spec: components: [{
		properties: {
			objects: [{
				kind: "ComponentDefinition"
				metadata: name: "trust-manager-v1alpha1-bundle"
				spec: {crate: "trust-manager", apiVersion: "v1alpha1"}
			}, {
				kind: "TraitDefinition"
				metadata: name: "trust-manager-v1alpha1-trust"
				spec: {crate: "trust-manager", apiVersion: "v1alpha1"}
			}] @exact()
		}
	}]
}]

"installs trust-manager v0.26.0 into cert-manager on every cluster, its webhook certificate from cert-manager": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "trust-manager": {
			type: "helmchart"
			properties: {
				chart: {source: "trust-manager", repoURL: _repo, version: "v0.26.0"}
				release: {name: "trust-manager", namespace: "cert-manager"}
				values: {
					crds: {enabled: true, keep: true} @exact()
					app: {
						trust: {namespace: "cert-manager"} @exact()
						// Helm's own certificate changes on every render: cert-manager issues it instead.
						webhook: tls: {
							helmCert: {enabled: false} @exact()
						}
						metrics: service: {
							servicemonitor: {enabled: false} @exact()
						}
					}
					defaultPackage: {enabled: true} @exact()
					secretTargets: {enabled: false} @exact()
					replicaCount: 1
					podDisruptionBudget: {enabled: false} @exact()
					resources?:         _|_
					nodeSelector?:      _|_
					tolerations?:       _|_
					affinity?:          _|_
					priorityClassName?: _|_
					imageRegistry?:     _|_
					imagePullSecrets?:  _|_
				} @exact()
			}
		}
		components: "crate-trust-manager": _crateDefs
		application: spec: {
			policies: [{type: "topology", name: "trust-manager-clusters", properties: {clusterLabelSelector: {}} @exact()}] @contains()
		}
		plan: {
			scenarios: "trust-manager-chart": true
			dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"the owners check reads the one CRD by name": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: {
		steps: [{name: "install-owners", properties: crdNames: ["bundles.trust.cert-manager.io"]}] @contains()
	}
}

"chartInstall false ships the definitions alone, needing no cert-manager": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-trust-manager": _crateDefs
		components: "trust-manager"?:      _|_
		plan: {
			scenarios: "trust-manager-chart": false
			dependencies: [{name: "cert-manager"}] @contains() @not()
		}
	}
}

"flux: a HelmRelease, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "trust-manager": {
			type: "k8s-objects"
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: _repo
				}, {
					kind: "HelmRelease"
					metadata: name: "trust-manager"
					spec: {
						targetNamespace: "cert-manager"
						chart: spec: {chart: "trust-manager", version: "v0.26.0"}
						values: app: trust: namespace: "cert-manager"
					}
				}] @exact()
			}
		}
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}, {name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"argo: an Argo CD Application that leaves the webhook's injected CA alone, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "trust-manager": properties: {
			objects: [{
				kind: "Application"
				metadata: name: "trust-manager"
				spec: {
					source: {repoURL: _repo, chart: "trust-manager", targetRevision: "v0.26.0", helm: values: =~"helmCert:\\n\\s+enabled: false"}
					destination: namespace: "cert-manager"
					ignoreDifferences: [{
						group: "admissionregistration.k8s.io"
						kind:  "ValidatingWebhookConfiguration"
						name:  "trust-manager"
						jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]
					}] @exact()
				}
			}] @exact()
		}
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"version takes a range within one minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~v0.26.0"
	expect: components: "trust-manager": properties: chart: version: "~v0.26.0"
}

"refuses a chart older than v0.26.0, whose public roots still hold the compromised eMudhra CAs": test.#AddonRender & {
	addon: ".."
	parameter: version: "v0.25.0"
	expect: error:      =~"version v0\\.25\\.0 is older than v0\\.26\\.0"
}

"refuses a range spanning minors on 0.x": test.#AddonRender & {
	addon: ".."
	parameter: version: "^v0.26.0 || ^v0.27.0"
	expect: error:      =~"version"
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "trust-manager"
	expect: components: "trust-manager": properties: {
		release: namespace: "trust-manager"
		values: app: trust: namespace: "cert-manager"
	}
}

"trustNamespace moves where sources are read from": test.#AddonRender & {
	addon: ".."
	parameter: trustNamespace: "trust"
	expect: components: "trust-manager": properties: values: app: trust: namespace: "trust"
}

"refuses a trustNamespace Kubernetes can't take": test.#AddonRender & {
	addon: ".."
	parameter: trustNamespace: "Trust_NS"
	expect: error:             =~"Trust_NS"
}

"defaultCAs false leaves the public roots package out": test.#AddonRender & {
	addon: ".."
	parameter: defaultCAs: false
	expect: components: "trust-manager": properties: values: defaultPackage: enabled: false
}

"secretTargets lets Bundles write the named Secrets": test.#AddonRender & {
	addon: ".."
	parameter: secretTargets: ["org-roots", "partner-roots"]
	expect: components: "trust-manager": properties: values: {
		secretTargets: {enabled: true, authorizedSecrets: ["org-roots", "partner-roots"]} @exact()
	}
}

"refuses a secretTargets name Kubernetes can't take": test.#AddonRender & {
	addon: ".."
	parameter: secretTargets: ["Org Roots"]
	expect: error: =~"Org Roots"
}

"replicas and highAvailability: two replicas with a PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: "trust-manager": properties: values: {
		replicaCount: 2
		podDisruptionBudget: enabled: true
	}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"monitoring adds the ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "trust-manager": properties: values: app: metrics: service: servicemonitor: enabled: true
}

"keepCRDs false lets the CRD go on uninstall": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: components: "trust-manager": properties: values: crds: keep: false
}

"resources reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "10m", memory: "64Mi"}, limits: memory: "256Mi"}
	expect: components: "trust-manager": properties: values: {
		resources: {requests: {cpu: "10m", memory: "64Mi"}, limits: {memory: "256Mi"} @exact()} @exact()
	}
}

"refuses a memory the API server can't read": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: memory: "64 MB"
	expect: error: =~"64 MB"
}

"pod settings reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: "kubernetes.io/arch": "arm64"
		tolerations: [{key: "dedicated", operator: "Equal", value: "platform", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["arm64"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "trust-manager": properties: values: {
		nodeSelector: {"kubernetes.io/arch": "arm64"} @exact()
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

"imageRegistry and imagePullSecrets reach both images": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: "trust-manager": properties: values: {
		imageRegistry: "registry.example.com"
		imagePullSecrets: [{name: "mirror-creds"}] @exact()
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {trustNamespace: "trust", values: app: trust: namespace: "elsewhere"}
	expect: components: "trust-manager": properties: values: app: trust: namespace: "elsewhere"
}

"values reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: values: {filterExpiredCertificates: enabled: true, app: logLevel: 2}
	expect: components: "trust-manager": properties: values: {
		filterExpiredCertificates: enabled: true
		app: {logLevel: 2, trust: namespace: "cert-manager"}
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "spoke"]
	expect: application: spec: {
		policies: [{type: "topology", name: "trust-manager-clusters", properties: {clusters: ["local", "spoke"], clusterLabelSelector?: _|_}}] @contains()
	}
}

"refused below Kubernetes 1.33, KubeVela 1.12's own floor": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.32.4"}
	expect: error: =~"1\\.33"
}
