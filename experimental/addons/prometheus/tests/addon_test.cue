import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// prometheus/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-prometheus"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["alert-rules", "scrape-config", "alertmanager-config"]
					TraitDefinition: ["service-monitor", "pod-monitor"]
					SourceDefinition: ["endpoint"]
				} for n in names {
					kind: k
					metadata: name: "prometheus-v1alpha1-\(n)"
					spec: {crate: "prometheus", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_raw: "https://raw.githubusercontent.com/prometheus-community/helm-charts"

// The ten CRD files the Job applies for a chart version.
_crds: {
	_v: string
	out: "\(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-alertmanagerconfigs.yaml \(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-alertmanagers.yaml \(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-podmonitors.yaml \(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-probes.yaml \(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-prometheusagents.yaml \(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-prometheuses.yaml \(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-prometheusrules.yaml \(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-scrapeconfigs.yaml \(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-servicemonitors.yaml \(_raw)/kube-prometheus-stack-\(_v)/charts/kube-prometheus-stack/charts/crds/crds/crd-thanosrulers.yaml"
}

// The Job applying the operator's CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^prometheus-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["prometheus-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "prometheus-addon"}] @exact()
	}
	traits: [{type: "service-account", properties: name: "prometheus-crds"}, {type: "json-patch"}]
}

_selectorsOpen: {
	serviceMonitorSelectorNilUsesHelmValues: false
	podMonitorSelectorNilUsesHelmValues:     false
	probeSelectorNilUsesHelmValues:          false
	scrapeConfigSelectorNilUsesHelmValues:   false
	ruleSelectorNilUsesHelmValues:           false
	serviceMonitorSelector?:                 _|_
	podMonitorSelector?:                     _|_
	probeSelector?:                          _|_
	scrapeConfigSelector?:                   _|_
	ruleSelector?:                           _|_
}

"installs kube-prometheus-stack 96.0.0 into monitoring, without its CRDs, after a Job applies them": test.#AddonRender & {
	addon: ".."
	expect: {
		components: prometheus: {
			type: "helmchart"
			dependsOn: [=~"^prometheus-crds-[0-9a-f]{10}$", "prometheus-cluster-name"] @exact()
			properties: {
				chart: {source: "kube-prometheus-stack", repoURL: "https://prometheus-community.github.io/helm-charts", version: "96.0.0"}
				release: {name: "prometheus", namespace: "monitoring"}
				options: includeCRDs: false
				values: {
					fullnameOverride:                   "prometheus"
					cleanPrometheusOperatorObjectNames: true
					crds: enabled: false
					global: {imageRegistry?: _|_, imagePullSecrets?: _|_}
					prometheusOperator: {
						featureGates: {StatusForConfigurationResources: true} @exact()
						podDisruptionBudget: enabled: false
						nodeSelector?: _|_
					}
					prometheus: {
						podDisruptionBudget: enabled: false
						prometheusSpec: _selectorsOpen & {
							replicas:       1
							retention:      "10d"
							retentionSize?: _|_
							storageSpec?:   _|_
							resources?:     _|_
						}
					}
					alertmanager: {
						enabled: true
						podDisruptionBudget: enabled: false
						alertmanagerSpec: replicas?: _|_
					}
					grafana: {
						enabled:                false
						forceDeployDatasources: true
						forceDeployDashboards:  true
					}
					nodeExporter: enabled:     true
					kubeStateMetrics: enabled: true
					kubeEtcd: enabled:              true
					kubeScheduler: enabled:         true
					kubeControllerManager: enabled: true
					kubeProxy: enabled:             true
					defaultRules: create:           true
				}
			}
		}
		components: "crate-prometheus": _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "96.0.0"}).out}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-prometheus", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "prometheus-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
				{name: "prometheus-keep-crds", type: "garbage-collect"},
			] @contains()
		}
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "prometheus-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "prometheus-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			subjects: [{kind: "ServiceAccount", name: "prometheus-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/helm-charts/"
	expect: application: spec: {
		components: [_crdsJob & {
			properties: env: [_, {value: =~"^https://mirror\\.example\\.com/helm-charts/kube-prometheus-stack-96\\.0\\.0/charts/kube-prometheus-stack/charts/crds/crds/crd-alertmanagerconfigs\\.yaml "}, _]
		}] @contains()
	}
}

"an older chart applies its own release's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "88.0.0"
	expect: {
		components: prometheus: properties: chart: version: "88.0.0"
		application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "88.0.0"}).out}, _]}] @contains()
	}
}

"refuses a chart older than 88.0.0, which has no operator feature gates": test.#AddonRender & {
	addon: ".."
	parameter: version: "87.0.0"
	expect: error:      =~"version 87\\.0\\.0 is older than 88\\.0\\.0"
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~96.0.0"}
	expect: error: =~"version ~96\\.0\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "observability"
	expect: components: prometheus: properties: release: namespace: "observability"
}

"retention, retentionSize and replicas reach Prometheus": test.#AddonRender & {
	addon: ".."
	parameter: {retention: "30d", retentionSize: "45GB", replicas: 2}
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: {retention: "30d", retentionSize: "45GB", replicas: 2}
}

"refuses a retention Prometheus can't read": test.#AddonRender & {
	addon: ".."
	parameter: retention: "10 days"
	expect: error:        =~"10 days"
}

"storage gives each replica a volume": test.#AddonRender & {
	addon: ".."
	parameter: storage: {size: "50Gi", storageClassName: "fast"}
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: storageSpec: {
		volumeClaimTemplate: spec: {
			accessModes: ["ReadWriteOnce"]
			resources: requests: storage: "50Gi"
			storageClassName: "fast"
		} @exact()
	} @exact()
}

"storage without a class takes the cluster's default": test.#AddonRender & {
	addon: ".."
	parameter: storage: size: "50Gi"
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: storageSpec: volumeClaimTemplate: spec: storageClassName?: _|_
}

"highAvailability adds PodDisruptionBudgets and a second Alertmanager": test.#AddonRender & {
	addon: ".."
	parameter: {highAvailability: true, replicas: 2}
	expect: components: prometheus: properties: values: {
		prometheusOperator: podDisruptionBudget: enabled: true
		prometheus: {podDisruptionBudget: enabled: true, prometheusSpec: replicas: 2}
		alertmanager: {podDisruptionBudget: enabled: true, alertmanagerSpec: replicas: 2}
	}
}

"refuses highAvailability over one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"alertmanager false and grafana true": test.#AddonRender & {
	addon: ".."
	parameter: {alertmanager: false, grafana: true}
	expect: components: prometheus: properties: values: {
		alertmanager: enabled: false
		grafana: {enabled: true, sidecar: datasources: alertmanager: enabled: false}
	}
}

"Grafana gets the Alertmanager data source while Alertmanager runs": test.#AddonRender & {
	addon: ".."
	expect: components: prometheus: properties: values: grafana: sidecar: datasources: alertmanager: enabled: true
}

"pod-monitor goes on any component whose pods carry its label, Ray's included": test.#AddonRender & {
	addon: ".."
	expect: components: "crate-prometheus": properties: objects: [{
		spec: components: [{
			properties: objects: [{
				kind: "TraitDefinition"
				metadata: name: "prometheus-v1alpha1-pod-monitor"
				spec: appliesToWorkloads: ["*"] @exact()
			}] @contains()
		}]
	}]
}

"grafana's dashboards and data source can be turned off": test.#AddonRender & {
	addon: ".."
	parameter: values: grafana: {forceDeployDatasources: false, forceDeployDashboards: false}
	expect: components: prometheus: properties: values: grafana: {enabled: false, forceDeployDatasources: false, forceDeployDashboards: false}
}

"nodeExporter and kubeStateMetrics off": test.#AddonRender & {
	addon: ".."
	parameter: {nodeExporter: false, kubeStateMetrics: false}
	expect: components: prometheus: properties: values: {nodeExporter: enabled: false, kubeStateMetrics: enabled: false}
}

"controlPlane false stops scraping etcd, the scheduler, the controller manager and kube-proxy": test.#AddonRender & {
	addon: ".."
	parameter: controlPlane: false
	expect: components: prometheus: properties: values: {
		kubeEtcd: enabled:              false
		kubeScheduler: enabled:         false
		kubeControllerManager: enabled: false
		kubeProxy: enabled:             false
	}
}

"defaultRules false drops the chart's rules": test.#AddonRender & {
	addon: ".."
	parameter: defaultRules: false
	expect: components: prometheus: properties: values: defaultRules: create: false
}

"monitorLabels narrows every selector to them": test.#AddonRender & {
	addon: ".."
	parameter: monitorLabels: team: "platform"
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: {
		for s in ["serviceMonitor", "podMonitor", "probe", "scrapeConfig", "rule"] {
			"\(s)Selector": {matchLabels: {team: "platform"} @exact()} @exact()
			"\(s)SelectorNilUsesHelmValues": false
		}
	}
}

"resources reach Prometheus alone": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: {cpu: "500m", memory: "2Gi"}
	expect: components: prometheus: properties: values: {
		prometheus: prometheusSpec: resources: requests: {cpu: "500m", memory: "2Gi"}
		prometheusOperator: resources?: _|_
		alertmanager: alertmanagerSpec: resources?: _|_
	}
}

"pod settings reach the operator, Prometheus, Alertmanager, kube-state-metrics and Grafana, not node-exporter": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		priorityClassName: "system-cluster-critical"
	}
	_p: {
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: prometheus: properties: values: {
		prometheusOperator: _p
		prometheus: prometheusSpec: _p
		alertmanager: alertmanagerSpec: _p
		"kube-state-metrics": _p
		grafana: _p
		"prometheus-node-exporter"?: _|_
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "x"}]
	expect: error: =~"topologyKey"
}

"imageRegistry and imagePullSecrets reach every image": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"]}
	expect: components: prometheus: properties: values: global: {
		imageRegistry: "registry.example.com"
		imagePullSecrets: [{name: "mirror-creds"}]
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {grafana: true, values: grafana: enabled: false}
	expect: components: prometheus: properties: values: grafana: enabled: false
}

"values reach the chart where no parameter goes, and can label monitors for the release again": test.#AddonRender & {
	addon: ".."
	parameter: values: prometheus: prometheusSpec: {serviceMonitorSelectorNilUsesHelmValues: true, scrapeInterval: "15s"}
	expect: components: prometheus: properties: values: prometheus: prometheusSpec: {serviceMonitorSelectorNilUsesHelmValues: true, scrapeInterval: "15s", podMonitorSelectorNilUsesHelmValues: false}
}

"flux: a HelmRelease that skips the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: prometheus: {
			type: "k8s-objects"
			dependsOn: [=~"^prometheus-crds-[0-9a-f]{10}$", "prometheus-cluster-name"] @exact()
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: "https://prometheus-community.github.io/helm-charts"
				}, {
					kind: "HelmRelease"
					metadata: name: "prometheus"
					spec: {
						targetNamespace: "monitoring"
						chart: spec: {chart: "kube-prometheus-stack", version: "96.0.0"}
						install: crds: "Skip"
						upgrade: crds: "Skip"
						values: fullnameOverride: "prometheus"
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
		components: prometheus: {
			dependsOn: [=~"^prometheus-crds-[0-9a-f]{10}$", "prometheus-cluster-name"] @exact()
			properties: {
				objects: [{
					kind: "Application"
					metadata: name: "prometheus"
					spec: {
						source: {repoURL: "https://prometheus-community.github.io/helm-charts", chart: "kube-prometheus-stack", targetRevision: "96.0.0", helm: {skipCrds: true, values: =~"fullnameOverride: prometheus"}}
						destination: namespace: "monitoring"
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
		components: "crate-prometheus": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "prometheus-crds-clean-up"}] @contains() @not()
		}
		components: "prometheus-crds-access"?: _|_
		components: prometheus?:               _|_
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-prometheus", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
	}
}

"the chart is refused below Kubernetes 1.25": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.24.9"}
	expect: error: =~"Kubernetes >=1\\.25\\.0; the cluster is v1\\.24\\.9"
}

"chartInstall false installs the definitions alone below Kubernetes 1.25": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.24.9"}
	expect: plan: scenarios: "prometheus-chart": false
}
