import "vela/test"

// The identity a crate install stamps on each of the spark crate's v1alpha1 definitions, which Applications name as
// spark/v1alpha1/<name>.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "spark-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "spark"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
		annotations: "definition.oam.dev/crate-full-name": "spark-v1alpha1-\(_name)"
	}
	spec: {crate: "spark", apiVersion: "v1alpha1"}
}

// The crate's install: an Application holding the v1alpha1 line's definitions.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-spark"
	spec: components: [{
		properties: {
			objects: [
				_crate & {kind: "ComponentDefinition", _name: "application"},
				_crate & {kind: "ComponentDefinition", _name: "connect"},
				_crate & {kind: "ComponentDefinition", _name: "scheduled-application"},
				_crate & {kind: "ComponentDefinition", _name: "service-account"},
				_crate & {kind: "WorkflowStepDefinition", _name: "wait"},
			] @exact()
		}
	}]
}]

_base:    "https://raw.githubusercontent.com/kubeflow/spark-operator/v2.6.1/config/crd/bases/sparkoperator.k8s.io_"
_crdURLs: "\(_base)sparkapplications.yaml \(_base)scheduledsparkapplications.yaml \(_base)sparkconnects.yaml"

// The Job applying the CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^spark-operator-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["spark-operator-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "spark-operator-addon"}] @exact()
	}
}

// The values every parameter maps onto, at their defaults.
_defaults: {
	hook: upgradeCrd: false
	image?: _|_
	controller: {
		replicas: 1
		batchScheduler: enable:      false
		podDisruptionBudget: enable: false
		featureGates?:      _|_
		workers?:           _|_
		resources?:         _|_
		nodeSelector?:      _|_
		tolerations?:       _|_
		affinity?:          _|_
		priorityClassName?: _|_
	}
	webhook: {
		enable:   true
		replicas: 1
		podDisruptionBudget: enable: false
		resources?:         _|_
		nodeSelector?:      _|_
		tolerations?:       _|_
		affinity?:          _|_
		priorityClassName?: _|_
	}
	spark: {
		jobNamespaces: [""] @exact()
		jobNamespaceSelector?: _|_
		serviceAccount: create: false
		rbac: create:           false
	}
	prometheus: podMonitor: create: false
	certManager: enable: false
}

_everywhere: {type: "topology", name: "deploy-spark-operator", properties: {clusterLabelSelector: {}} @exact()}
_existing: {
	name: "spark-operator-existing"
	type: "spark-operator-check"
	properties: {policies: ["deploy-spark-operator"], namespace: "spark-operator", release: "spark-operator"} @exact()
}

"installs the Kubeflow chart into spark-operator on every cluster, without its CRDs, after a Job applies them": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "spark-operator": {
			type: "helmchart"
			dependsOn: [=~"^spark-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "spark-operator", repoURL: "https://kubeflow.github.io/spark-operator", version: "2.6.1"}
				release: {name: "spark-operator", namespace: "spark-operator"}
				options: includeCRDs: false
				values: _defaults
			}
		}
		components: "crate-spark": _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: _crdURLs}, _]}] @contains()
			policies: [
				_everywhere,
				{type: "topology", name: "deploy-spark-operator-hub", properties: {clusters: ["local"]} @exact()},
				{name: "spark-operator-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
			] @contains()
			workflow: {
				steps: [{name: "install-owners"}, _existing, {name: "deploy", properties: policies: ["deploy-spark-operator", "spark-operator-chart"]}, {name: "deploy-hub"}, {name: "crate-spark"}] @exact()
			}
		}
		// The shared install's check step and the second-operator check.
		definitions: {WorkflowStepDefinition: {"spark-operator-install-check": _, "spark-operator-check": _}} @exact()
		plan: {
			dependencies: [{name: "volcano"}] @contains() @not()
		}
	}
}

"names the three CRDs for the owners check": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: {
		steps: [{
			name: "install-owners"
			properties: {
				crdNames: ["sparkapplications.sparkoperator.k8s.io", "scheduledsparkapplications.sparkoperator.k8s.io", "sparkconnects.sparkoperator.k8s.io"] @exact()
			}
		}] @contains()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "spark-operator-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "spark-operator-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			subjects: [{kind: "ServiceAccount", name: "spark-operator-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"the resource tree rules go to the hub alone": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["batch"]
	expect: {
		components: "spark-operator-topology": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "ConfigMap"
				metadata: {
					name:      "spark-operator-topology"
					namespace: "vela-system"
					labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "json"}
				}
				data: rules: =~#"\{"parentResourceType":\{"group":"sparkoperator\.k8s\.io","kind":"ScheduledSparkApplication"\},"childrenResourceType":\[\{"apiVersion":"sparkoperator\.k8s\.io/v1beta2","kind":"SparkApplication"\}\]\}"#
			}]
		}
		application: spec: {
			policies: [
				{type: "topology", name: "deploy-spark-operator", properties: {clusters: ["batch"]} @exact()},
				{type: "topology", name: "deploy-spark-operator-hub", properties: clusters: ["local"]},
				{type: "override", name: "spark-operator-hub", properties: selector: ["spark-operator-topology"]},
			] @contains()
		}
	}
}

"the tree shows a SparkApplication's driver pod and UI service, and a Connect server's pod and service": test.#AddonRender & {
	addon: ".."
	expect: components: "spark-operator-topology": properties: objects: [{
		data: rules: =~#"\{"parentResourceType":\{"group":"sparkoperator\.k8s\.io","kind":"SparkApplication"\},"childrenResourceType":\[\{"apiVersion":"v1","kind":"Pod"\},\{"apiVersion":"v1","kind":"Service"\}\]\},\{"parentResourceType":\{"group":"sparkoperator\.k8s\.io","kind":"SparkConnect"\},"childrenResourceType":\[\{"apiVersion":"v1","kind":"Pod"\},\{"apiVersion":"v1","kind":"Service"\}\]\}"#
	}]
}

"chartInstall false installs the definitions and the tree rules alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: {
			"crate-spark":             _crateDefs
			"spark-operator-topology": _
			"spark-operator"?:         _|_
		}
		application: spec: {
			components: [{type: "task"}] @contains() @not()
			workflow: {
				steps: [{name: "deploy-hub"}, {name: "crate-spark"}] @exact()
			}
		}
	}
}

"installWith flux renders a HelmRelease of the same chart, without its CRDs": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "spark-operator": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://kubeflow.github.io/spark-operator"
			}, {
				kind: "HelmRelease"
				spec: {
					releaseName:     "spark-operator"
					targetNamespace: "spark-operator"
					chart: spec: {chart: "spark-operator", version: "2.6.1"}
					install: crds: "Skip"
					upgrade: crds: "Skip"
					values: _defaults
				}
			}]
		}
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

// The webhook writes its own CA into both webhook configurations, which Argo CD would otherwise put back on each sync.
"installWith argo renders an Argo CD Application that leaves the webhooks' caBundle alone": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "spark-operator": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "Application"
				spec: {
					source: {repoURL: "https://kubeflow.github.io/spark-operator", chart: "spark-operator", targetRevision: "2.6.1", helm: skipCrds: true}
					ignoreDifferences: [
						{group: "admissionregistration.k8s.io", kind: "MutatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
						{group: "admissionregistration.k8s.io", kind: "ValidatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
					] @exact()
				}
			}]
		}
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"another 2.6 patch release fetches its own CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.6.2"
	expect: {
		components: "spark-operator": properties: chart: version: "2.6.2"
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: =~"/kubeflow/spark-operator/v2\\.6\\.2/config/crd/bases/sparkoperator\\.k8s\\.io_sparkapplications\\.yaml "}, _]}] @contains()
		}
	}
}

"refuses a chart older than 2.6.0, the first past the critical advisory and taking the selector as an object": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.5.2"
	expect: error:      =~"version 2\\.5\\.2 is older than 2\\.6\\.0"
}

"refuses another major": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error:      =~"3\\.0\\.0"
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~2.6.0"}
	expect: error: =~"version ~2\\.6\\.0 is a range"
}

"deploys to the named clusters": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["batch", "edge"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-spark-operator", properties: {clusters: ["batch", "edge"]} @exact()}] @contains()
	}
}

"an empty clusters list is every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: []
	expect: application: spec: {
		policies: [_everywhere] @contains()
	}
}

"namespace moves the release and the check with it": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "spark"
	expect: {
		components: "spark-operator": properties: release: namespace: "spark"
		application: spec: workflow: {
			steps: [{name: "spark-operator-existing", properties: namespace: "spark"}] @contains()
		}
	}
}

"releaseName reaches the check, so the release being taken over is the addon's own": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "spark"
	expect: application: spec: workflow: {
		steps: [{name: "spark-operator-existing", properties: release: "spark"}] @contains()
	}
}

"jobNamespaces narrows the operator to those namespaces": test.#AddonRender & {
	addon: ".."
	parameter: jobNamespaces: ["team-a", "team-b"]
	expect: components: "spark-operator": properties: values: spark: {
		jobNamespaces: ["team-a", "team-b"] @exact()
		jobNamespaceSelector?: _|_
	}
}

"jobNamespaceLabels alone serves the labelled namespaces only": test.#AddonRender & {
	addon: ".."
	parameter: jobNamespaceLabels: "spark.example.com/enabled": "true"
	expect: components: "spark-operator": properties: values: spark: {
		jobNamespaces: [] @exact()
		jobNamespaceSelector: {matchLabels: {"spark.example.com/enabled": "true"}} @exact()
	}
}

"jobNamespaceLabels beside jobNamespaces serves both": test.#AddonRender & {
	addon: ".."
	parameter: {jobNamespaces: ["team-a"], jobNamespaceLabels: spark: "on"}
	expect: components: "spark-operator": properties: values: spark: {
		jobNamespaces: ["team-a"] @exact()
		jobNamespaceSelector: matchLabels: spark: "on"
	}
}

"refuses an empty jobNamespaces, which would serve nothing": test.#AddonRender & {
	addon: ".."
	parameter: jobNamespaces: []
	expect: error: =~"jobNamespaces is empty"
}

"gangScheduling volcano brings volcano 2.0.0 in first and makes it every app's scheduler": test.#AddonRender & {
	addon: ".."
	parameter: gangScheduling: "volcano"
	expect: {
		components: "spark-operator": properties: values: controller: {
			batchScheduler: {enable: true, default: "volcano"} @exact()
		}
		plan: {
			scenarios: volcano: true
			dependencies: [{name: "volcano", version: ">=2.0.0"}] @contains()
		}
	}
}

"chartInstall false leaves volcano out, whatever gangScheduling says": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, gangScheduling: "volcano"}
	expect: plan: {
		scenarios: volcano: false
		dependencies: [{name: "volcano"}] @contains() @not()
	}
}

"featureGates become the chart's list, a gate it doesn't name included": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: {PartialRestart: true, LoadSparkDefaults: false, SomethingNew: true}
	expect: components: "spark-operator": properties: values: controller: {
		featureGates: [
			{name: "LoadSparkDefaults", enabled: false},
			{name: "PartialRestart", enabled: true},
			{name: "SomethingNew", enabled: true},
		] @exact()
	}
}

"refuses DefaultTimeToLive, which deletes finished runs KubeVela would make again": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: DefaultTimeToLive: true
	expect: error: =~"featureGates DefaultTimeToLive deletes finished SparkApplications, which KubeVela applies again and so runs again"
}

"DefaultTimeToLive off is accepted": test.#AddonRender & {
	addon: ".."
	parameter: featureGates: DefaultTimeToLive: false
	expect: components: "spark-operator": properties: values: controller: {
		featureGates: [{name: "DefaultTimeToLive", enabled: false}] @exact()
	}
}

"workers sets the controller's reconcile concurrency": test.#AddonRender & {
	addon: ".."
	parameter: workers: 20
	expect: components: "spark-operator": properties: values: controller: workers: 20
}

"replicas reach the controller and the webhook": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: "spark-operator": properties: values: {
		controller: {replicas: 2, podDisruptionBudget: enable: false}
		webhook: {replicas: 2, podDisruptionBudget: enable: false}
	}
}

"highAvailability adds both PodDisruptionBudgets": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: "spark-operator": properties: values: {
		controller: podDisruptionBudget: enable: true
		webhook: podDisruptionBudget: enable:    true
	}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"monitoring adds the chart's PodMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "spark-operator": properties: values: prometheus: podMonitor: create: true
}

"certManager takes the webhook's certificate from cert-manager": test.#AddonRender & {
	addon: ".."
	parameter: certManager: true
	expect: components: "spark-operator": properties: values: certManager: enable: true
}

"the pod settings reach the controller and the webhook alike": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "1Gi"}
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "spark-operator": properties: values: {
		for p in ["controller", "webhook"] {
			(p): {
				resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "1Gi"} @exact()
				nodeSelector: {pool: "system"} @exact()
				tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}] @exact()
				affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
				priorityClassName: "system-cluster-critical"
			}
		}
	}
}

"imageRegistry and imagePullSecrets reach the one image both pods run": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/mirror/", imagePullSecrets: ["pull"]}
	expect: components: "spark-operator": properties: values: {
		image: {
			registry: "registry.example.com/mirror"
			pullSecrets: [{name: "pull"}] @exact()
		} @exact()
	}
}

"crdsURL points the Job at a mirror of the repository's layout": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/raw/kubeflow/spark-operator/"
	expect: application: spec: {
		components: [_crdsJob & {
			properties: env: [_, {value: =~"^https://mirror\\.example\\.com/raw/kubeflow/spark-operator/v2\\.6\\.1/config/crd/bases/sparkoperator\\.k8s\\.io_sparkapplications\\.yaml "}, _]
		}] @contains()
	}
}

"values win over the parameter they override, and change nothing else": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {controller: {replicas: 3, logLevel: "debug"}, spark: jobNamespaces: ["default"]}}
	expect: components: "spark-operator": properties: values: {
		controller: {replicas: 3, logLevel: "debug"}
		webhook: replicas: 2
		spark: {jobNamespaces: ["default"] @exact(), serviceAccount: create: false}
	}
}

"the check step is hidden from pickers": test.#AddonRender & {
	addon: ".."
	expect: definitions: WorkflowStepDefinition: "spark-operator-check": metadata: labels: "custom.definition.oam.dev/ui-hidden": "true"
}
