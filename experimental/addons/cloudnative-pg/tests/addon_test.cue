import "vela/test"

// The cloudnative-pg crate's install: an Application holding the v1alpha1 line's definitions, which Applications name
// as cloudnative-pg/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-cloudnative-pg"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["cluster", "database"]
					TraitDefinition: ["pooler", "scheduled-backup"]
					WorkflowStepDefinition: ["backup"]
					SourceDefinition: ["connection"]
				} for n in names {
					kind: k
					metadata: name: "cloudnative-pg-v1alpha1-\(n)"
					spec: {crate: "cloudnative-pg", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

// The barman-cloud crate with backups off: installed, its one line switched off, so no definitions.
_barmanOff: properties: objects: [{
	kind: "Application"
	metadata: {
		name: "crate-barman-cloud"
		annotations: "crates.oam.dev/lines": "{\"v1alpha1\":false}"
	}
	spec: {
		components: [] @exact()
	}
}]

// The barman-cloud crate's install, with backups on.
_barmanDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-barman-cloud"
	spec: components: [{
		properties: {
			objects: [{
				kind: "ComponentDefinition"
				metadata: name: "barman-cloud-v1alpha1-object-store"
				spec: {crate: "barman-cloud", apiVersion: "v1alpha1"}
			}] @contains()
		}
	}]
}]

_pg: "ghcr.io/cloudnative-pg/postgresql"

// The ClusterImageCatalog every cluster component picks its image from, by major.
_catalog: {
	_type:     *"standard" | "minimal"
	_registry: *"ghcr.io" | string
	name:      "cloudnative-pg-images"
	type:      "k8s-objects"
	properties: {
		objects: [{
			apiVersion: "postgresql.cnpg.io/v1"
			kind:       "ClusterImageCatalog"
			metadata: name: "cloudnative-pg"
			spec: {
				images: [
					{major: 15, image: =~"^\(_registry)/cloudnative-pg/postgresql:15\\.[0-9]+-[0-9]{12}-\(_type)-trixie@sha256:[0-9a-f]{64}$"},
					{major: 16, image: =~"^\(_registry)/cloudnative-pg/postgresql:16\\.[0-9]+-[0-9]{12}-\(_type)-trixie@sha256:[0-9a-f]{64}$"},
					{major: 17, image: =~"^\(_registry)/cloudnative-pg/postgresql:17\\.[0-9]+-[0-9]{12}-\(_type)-trixie@sha256:[0-9a-f]{64}$"},
					{major: 18, image: =~"^\(_registry)/cloudnative-pg/postgresql:18\\.[0-9]+-[0-9]{12}-\(_type)-trixie@sha256:[0-9a-f]{64}$"},
					{major: 19, image: =~"^\(_registry)/cloudnative-pg/postgresql:19\\.[0-9]+-[0-9]{12}-\(_type)-trixie@sha256:[0-9a-f]{64}$"},
				]
				componentImages: [{key: "pgbouncer", image: =~"^\(_registry)/cloudnative-pg/pgbouncer:[0-9.]+@sha256:[0-9a-f]{64}$"}]
			} @exact()
		}] @exact()
	}
}

"installs the CloudNativePG operator into cnpg-system, with its CRDs, and no backup plugin": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "cloudnative-pg": {
			type:       "helmchart"
			dependsOn?: _|_
			properties: {
				chart: {source: "cloudnative-pg", repoURL: "https://cloudnative-pg.io/charts", version: "0.30.0"}
				release: {name: "cloudnative-pg", namespace: "cnpg-system"}
				options?: _|_
				healthStatus: [{resource: {kind: "Deployment", name: "cloudnative-pg"}}]
				values: {
					replicaCount: 1
					podDisruptionBudget: enabled:  false
					monitoring: podMonitorEnabled: false
					config: {
						data: {} @exact()
					}
					crds?:             _|_
					image?:            _|_
					imagePullSecrets?: _|_
					resources?:        _|_
					nodeSelector?:     _|_
					tolerations?:      _|_
					affinity?:         _|_
				}
			}
		}
		components: "plugin-barman-cloud"?: _|_
		components: "crate-cloudnative-pg": _crateDefs
		components: "crate-barman-cloud":   _barmanOff
		components: "cloudnative-pg-images": _catalog & {dependsOn: ["cloudnative-pg"]}
		application: spec: {
			policies: [
				{type: "topology", name: "deploy-cloudnative-pg", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "cloudnative-pg-keep-crds", type: "garbage-collect"},
				{name: "cloudnative-pg-keep-images", type: "garbage-collect", properties: rules: [{selector: componentNames: ["cloudnative-pg-images"], strategy: "never"}]},
				{name: "cloudnative-pg-adopt-images", type: "take-over", properties: rules: [{selector: componentNames: ["cloudnative-pg-images"]}]},
			] @contains()
		}
		plan: {
			scenarios: {backups: false, "backups-chart": false}
			dependencies: [{name: "cert-manager"}] @contains() @not()
		}
	}
}

"backups add the Barman Cloud Plugin after the operator, the barman-cloud crate, and cert-manager": test.#AddonRender & {
	addon: ".."
	parameter: backups: true
	expect: {
		components: "plugin-barman-cloud": {
			type: "helmchart"
			dependsOn: ["cloudnative-pg"]
			properties: {
				chart: {source: "plugin-barman-cloud", repoURL: "https://cloudnative-pg.io/charts", version: "0.9.0"}
				release: {name: "plugin-barman-cloud", namespace: "cnpg-system"}
				healthStatus: [{resource: {kind: "Deployment", name: "plugin-barman-cloud"}}]
				values: {
					replicaCount:      1
					image?:            _|_
					sidecarImage?:     _|_
					imagePullSecrets?: _|_
				}
			}
		}
		components: "crate-barman-cloud": _barmanDefs
		plan: {
			scenarios: {backups: true, "backups-chart": true}
			dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"backupPluginVersion picks the plugin's chart": test.#AddonRender & {
	addon: ".."
	parameter: {backups: true, backupPluginVersion: "0.8.1"}
	expect: components: "plugin-barman-cloud": properties: chart: version: "0.8.1"
}

"backups without the chart install the barman-cloud definitions, without cert-manager": test.#AddonRender & {
	addon: ".."
	parameter: {backups: true, chartInstall: false}
	expect: {
		components: "crate-barman-cloud":   _barmanDefs
		components: "plugin-barman-cloud"?: _|_
		components: "cloudnative-pg"?:      _|_
		plan: {
			dependencies: [{name: "cert-manager"}] @contains() @not()
		}
	}
}

"chartInstall false ships the definitions and the image catalog alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-cloudnative-pg": _crateDefs
		components: "cloudnative-pg-images": _catalog & {dependsOn?: _|_}
		components: "cloudnative-pg"?: _|_
		application: spec: {
			components: [{type: "helmchart"}] @contains() @not()
		}
	}
}

"a range within the pinned minor is taken": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.30.0"
	expect: components: "cloudnative-pg": properties: chart: version: "~0.30.0"
}

"refuses a chart older than 0.30.0, whose operator can't generate role passwords": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.29.2"
	expect: error:      =~"version 0\\.29\\.2 is older than 0\\.30\\.0"
}

"refuses a range spanning minors of a 0.x chart": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.30.0 <0.32.0"
	expect: error:      =~"0\\.30\\.0 <0\\.32\\.0"
}

"namespace moves both releases": test.#AddonRender & {
	addon: ".."
	parameter: {namespace: "postgres", backups: true}
	expect: components: {
		"cloudnative-pg": properties: release: namespace:      "postgres"
		"plugin-barman-cloud": properties: release: namespace: "postgres"
	}
}

"replicas reach the operator and the plugin": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, backups: true}
	expect: components: {
		"cloudnative-pg": properties: values: replicaCount:      2
		"plugin-barman-cloud": properties: values: replicaCount: 2
	}
}

"highAvailability adds the operator's PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: {highAvailability: true, replicas: 2}
	expect: components: "cloudnative-pg": properties: values: podDisruptionBudget: enabled: true
}

"refuses highAvailability over one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"monitoring adds the operator's PodMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "cloudnative-pg": properties: values: monitoring: podMonitorEnabled: true
}

"instanceManagerInPlaceUpdates swaps the instance manager in place on an operator upgrade": test.#AddonRender & {
	addon: ".."
	parameter: instanceManagerInPlaceUpdates: true
	expect: components: "cloudnative-pg": properties: values: config: {
		data: {ENABLE_INSTANCE_MANAGER_INPLACE_UPDATES: "true"} @exact()
	}
}

"postgresImages minimal fills the catalog with minimal images": test.#AddonRender & {
	addon: ".."
	parameter: postgresImages: "minimal"
	expect: components: "cloudnative-pg-images": _catalog & {_type: "minimal"}
}

"refuses the system images, which carry the in-tree Barman Cloud": test.#AddonRender & {
	addon: ".."
	parameter: postgresImages: "system"
	expect: error:             =~"parameter postgresImages: conflicting values"
}

"resources reach the operator and the plugin": test.#AddonRender & {
	addon: ".."
	parameter: {backups: true, resources: requests: {cpu: "100m", memory: "128Mi"}}
	expect: components: {
		"cloudnative-pg": properties: values: resources: requests: {cpu: "100m", memory: "128Mi"}
		"plugin-barman-cloud": properties: values: resources: requests: {cpu: "100m", memory: "128Mi"}
	}
}

"pod settings reach the operator and the plugin": test.#AddonRender & {
	addon: ".."
	parameter: {
		backups: true
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["platform"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	_p: {
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["platform"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: {
		"cloudnative-pg": properties: values:      _p
		"plugin-barman-cloud": properties: values: _p
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "x"}]
	expect: error: =~"topologyKey"
}

"imageRegistry reaches the operator, the plugin and every Postgres and PgBouncer image": test.#AddonRender & {
	addon: ".."
	parameter: {backups: true, imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: {
		"cloudnative-pg": properties: values: {
			image: repository: "registry.example.com/cloudnative-pg/cloudnative-pg"
			imagePullSecrets: [{name: "mirror-creds"}]
			config: data: PULL_SECRET_NAME: "mirror-creds"
		}
		"plugin-barman-cloud": properties: values: {
			image: registry:        "registry.example.com"
			sidecarImage: registry: "registry.example.com"
			imagePullSecrets: [{name: "mirror-creds"}]
		}
		"cloudnative-pg-images": _catalog & {_registry: "registry\\.example\\.com"}
	}
}

"values win over a parameter's mapping, keyed by chart": test.#AddonRender & {
	addon: ".."
	parameter: {
		backups:  true
		replicas: 2
		values: {
			"cloudnative-pg": {replicaCount: 3, config: data: CLUSTERS_ROLLOUT_DELAY: "60"}
			"plugin-barman-cloud": logLevel: "debug"
		}
	}
	expect: components: {
		"cloudnative-pg": properties: values: {replicaCount: 3, config: data: CLUSTERS_ROLLOUT_DELAY: "60"}
		"plugin-barman-cloud": properties: values: {replicaCount: 2, logLevel: "debug"}
	}
}

"flux: HelmReleases for the operator, then the plugin, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", backups: true}
	expect: {
		components: "cloudnative-pg": {
			type: "k8s-objects"
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: "https://cloudnative-pg.io/charts"
				}, {
					kind: "HelmRelease"
					metadata: name: "cloudnative-pg"
					spec: {
						targetNamespace: "cnpg-system"
						chart: spec: {chart: "cloudnative-pg", version: "0.30.0"}
						install: crds:        "CreateReplace"
						values: replicaCount: 1
					}
				}] @exact()
			}
		}
		components: "plugin-barman-cloud": {
			type: "k8s-objects"
			dependsOn: ["cloudnative-pg"] @exact()
			properties: objects: [{
				kind: "HelmRelease"
				metadata: name: "plugin-barman-cloud"
				spec: {
					chart: spec: {chart: "plugin-barman-cloud", version: "0.9.0"}
					dependsOn: [{name: "cloudnative-pg", namespace: "vela-system"}]
				}
			}] @exact()
		}
		// The plugin goes before the operator on disable.
		application: spec: policies: [{name: "cloudnative-pg-gc-order", type: "garbage-collect", properties: order: "dependency"}] @contains()
		components: "cloudnative-pg-images": dependsOn: ["cloudnative-pg"]
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}, {name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"argo: an Argo CD Application for the operator, server-side, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "cloudnative-pg": properties: {
			objects: [{
				kind: "Application"
				metadata: name: "cloudnative-pg"
				spec: {
					source: {repoURL: "https://cloudnative-pg.io/charts", chart: "cloudnative-pg", targetRevision: "0.30.0", helm: {skipCrds?: _|_, values: =~"replicaCount: 1"}}
					destination: namespace: "cnpg-system"
					syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true"]
				}
			}] @exact()
		}
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-cloudnative-pg", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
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
	expect: plan: scenarios: "cloudnative-pg-chart": false
}
