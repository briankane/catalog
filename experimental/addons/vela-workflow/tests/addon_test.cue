import "vela/test"

_repo: "https://kubevela.github.io/charts"

// The CRDs Job, as it runs for one release of the chart's CRDs.
_crdJob: {
	_version: *"0.8.1" | string
	_url:     *"https://raw.githubusercontent.com/kubevela/workflow" | string
	out: {
		type: "task"
		properties: {
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "FIELD_MANAGER", value: "vela-workflow-addon"},
				{name: "CRDS_URL", value: "\(_url)/v\(_version)/charts/vela-workflow/crds"},
			] @exact()
			cmd: ["sh", "-c", =~"kubectl apply --server-side --force-conflicts --field-manager=\"\\$FIELD_MANAGER\" -f /tmp/crds/core.oam.dev_workflowruns.yaml"]
		}
	}
}

_health: [{resource: {kind: "Deployment", name: "vela-workflow"}, condition: type: "Available"}]

// The check that no other vela-workflow controller runs where this one goes, ahead of the deploy.
_existing: {
	name: "vela-workflow-existing"
	type: "vela-workflow-check"
	properties: {policies: ["deploy-vela-workflow"], release: "vela-workflow"} @exact()
}

_steps: [
	{name: "install-owners", type: "vela-workflow-install-check", properties: {
		crdNames: ["workflowruns.core.oam.dev"] @exact()
	}},
	_existing,
	{name: "deploy", type: "deploy", properties: {policies: ["deploy-vela-workflow", "vela-workflow-components"]} @exact()},
]

"installs chart 0.8.1 on the hub alone, as release vela-workflow in vela-system, with the CRDs from the Job": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "vela-workflow": {
			type: "helmchart"
			dependsOn: [=~"^vela-workflow-crds-[0-9a-f]{10}$"]
			properties: {
				chart: {source: "vela-workflow", repoURL: _repo, version: "0.8.1"}
				release: {name: "vela-workflow", namespace: "vela-system"}
				healthStatus: _health
				options: includeCRDs: false
				values: {
					builtinDefinitions: {enabled: true} @exact()
					replicaCount:         1
					concurrentReconciles: 4
					kubeClient: {qps: 500, burst: 1000} @exact()
					workflow: {
						backoff: {
							maxTime: {waitState: 60, failedState: 300} @exact()
						}
						step: {errorRetryTimes: 10, forEachMaxItems: 50} @exact()
						enableSuspendOnFailure:    false
						enableCelExpressions:      false
						enableWatchEventListener:  false
						disableWorkflowHTTP:       false
						blockPrivateHTTPAddresses: false
						http: {maxTimeout: "60s", maxResponseBytes: 1048576} @exact()
					} @exact()
					featureGates: {enableCueExpVariable: true} @exact()
					image: {pullPolicy: "IfNotPresent"} @exact()
					resources: {
						requests: {cpu: "50m", memory: "20Mi"} @exact()
						limits: {cpu: "500m", memory: "1Gi"} @exact()
					} @exact()
					podDisruptionBudget: {enabled: false} @exact()
					metrics: {serviceMonitor: {enabled: false} @exact()} @exact()
					imageRegistry?:     _|_
					imagePullSecrets?:  _|_
					nodeSelector?:      _|_
					tolerations?:       _|_
					affinity?:          _|_
					priorityClassName?: _|_
				} @exact()
			}
		}
		application: spec: {
			components: [
				{name: "vela-workflow"},
				{name: "vela-workflow-crds-access"},
				(_crdJob & {}).out,
			] @exact()
			policies: [
				{type: "take-over", name: "vela-workflow-take-over", properties: rules: [
					{selector: {componentNames: ["vela-workflow"], resourceTypes: ["ConfigMap"], resourceNames: ["vela-workflow-helm-release"]} @exact()},
				] @exact()},
				{type: "garbage-collect", name: "vela-workflow-crds-clean-up"},
				{type: "topology", name: "deploy-vela-workflow", properties: {clusters: ["local"]} @exact()},
				{type: "override", name: "vela-workflow-components", properties: selector: ["vela-workflow", "vela-workflow-crds-access", =~"^vela-workflow-crds-[0-9a-f]{10}$"]},
			] @exact()
			workflow: {
				steps: _steps @exact()
			}
		}
		plan: scenarios: {flux: false, argo: false, "event-listener": false}
	}
}

"the CRDs Job applies workflowruns always, and KubeVela's three CRDs only where nothing else writes them": test.#AddonRender & {
	addon: ".."
	// kubectl leaves managedFields out of what it prints unless asked.
	expect: application: spec: components: [_, _, {properties: cmd: ["sh", "-c", =~"for f in core.oam.dev_workflows.yaml core.oam.dev_workflowstepdefinitions.yaml cue.oam.dev_packages.yaml; do\n\tlive=\\$\\(kubectl get -f \"/tmp/crds/\\$f\" --ignore-not-found --show-managed-fields -o json\\)"]}]
}

"names only the controller's own CRD for the owners check, never KubeVela's": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{name: "install-owners", properties: {
		crdNames: ["workflowruns.core.oam.dev"] @exact()
	}}, _, _]
}

"version picks the chart and the CRDs Job's release": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.8.2"
	expect: {
		components: "vela-workflow": properties: chart: version: "0.8.2"
		application: spec: components: [_, _, (_crdJob & {_version: "0.8.2"}).out]
	}
}

"refuses a range reaching below 0.8.1": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.8.0"
	expect: error:      =~"version ~0.8.0 starts below 0.8.1, the oldest this addon supports"
}

"refuses a chart older than 0.8.1, whose built-in steps would take KubeVela's over": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.8.0"
	expect: error:      =~"version 0.8.0 is older than 0.8.1, the oldest this addon supports"
}

"refuses a 0.7 version, as the old addon's image tag, naming the one to set": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.7.2"
	expect: error:      =~"version 0.7.2 is the 0.7 controller, which the old addon ran: set version=0.8.1 for this one, or leave it out"
}

"crdsURL mirrors the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/workflow/"
	expect: application: spec: components: [_, _, (_crdJob & {_url: "https://mirror.example.com/workflow"}).out]
}

"replicas and highAvailability reach the controller and its PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, highAvailability: true}
	expect: components: "vela-workflow": properties: values: {
		replicaCount: 2
		podDisruptionBudget: {enabled: true, minAvailable: 1} @exact()
	}
}

"refuses highAvailability with one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every node drain"
}

"monitoring turns on the metrics Service and ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "vela-workflow": properties: values: metrics: serviceMonitor: enabled: true
}

"concurrentReconciles, kubeQPS and kubeBurst reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: {concurrentReconciles: 8, kubeQPS: 50, kubeBurst: 100}
	expect: components: "vela-workflow": properties: values: {
		concurrentReconciles: 8
		kubeClient: {qps: 50, burst: 100}
	}
}

"the backoff and retry settings reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: {maxWorkflowWaitBackoffTime: 30, maxWorkflowFailedBackoffTime: 120, maxWorkflowStepErrorRetryTimes: 3, forEachMaxItems: 200}
	expect: components: "vela-workflow": properties: values: workflow: {
		backoff: maxTime: {waitState: 30, failedState: 120}
		step: {errorRetryTimes: 3, forEachMaxItems: 200}
	}
}

"suspendOnFailure and celExpressions turn on their gates": test.#AddonRender & {
	addon: ".."
	parameter: {suspendOnFailure: true, celExpressions: true}
	expect: components: "vela-workflow": properties: values: workflow: {
		enableSuspendOnFailure: true
		enableCelExpressions:   true
	}
}

"http settings reach the controller, enabled false turning outbound HTTP off": test.#AddonRender & {
	addon: ".."
	parameter: http: {enabled: false, blockPrivateAddresses: true, maxTimeout: "2m", maxResponseBytes: 4096}
	expect: components: "vela-workflow": properties: values: workflow: {
		disableWorkflowHTTP:       true
		blockPrivateHTTPAddresses: true
		http: {maxTimeout: "2m", maxResponseBytes: 4096}
	}
}

"refuses an http maxTimeout that isn't a Go duration": test.#AddonRender & {
	addon: ".."
	parameter: http: maxTimeout: "60"
	expect: error: =~"60"
}

"watchEventListeners turns on the gate and brings kube-trigger": test.#AddonRender & {
	addon: ".."
	parameter: watchEventListeners: true
	expect: {
		components: "vela-workflow": properties: values: workflow: enableWatchEventListener: true
		plan: {
			scenarios: "event-listener": true
			dependencies: [{name: "kube-trigger", version: ">=1.0.0"}] @contains()
		}
	}
}

"enableCueExpVariable false leaves the CUE experiment variable out": test.#AddonRender & {
	addon: ".."
	parameter: enableCueExpVariable: false
	expect: components: "vela-workflow": properties: values: featureGates: enableCueExpVariable: false
}

"resources reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "100m", memory: "64Mi"}, limits: {cpu: 1, memory: "2Gi"}}
	expect: components: "vela-workflow": properties: values: {
		resources: {
			requests: {cpu: "100m", memory: "64Mi"} @exact()
			limits: {cpu: 1, memory: "2Gi"} @exact()
		} @exact()
	}
}

"scheduling reaches the controller": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: "kubernetes.io/os": "linux"
		tolerations: [{key: "control", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "vela-workflow": properties: values: {
		nodeSelector: {"kubernetes.io/os": "linux"} @exact()
		tolerations: [{key: "control", operator: "Exists", effect: "NoSchedule"}] @exact()
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		priorityClassName: "system-cluster-critical"
	}
}

"imagePullPolicy reaches the controller": test.#AddonRender & {
	addon: ".."
	parameter: imagePullPolicy: "Always"
	expect: components: "vela-workflow": properties: values: image: pullPolicy: "Always"
}

"imageRegistry ends in a slash, as the chart joins it straight onto each image": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com/mirror"
	expect: components: "vela-workflow": properties: values: imageRegistry: "registry.example.com/mirror/"
}

"imagePullSecrets reach the controller and the hook Jobs": test.#AddonRender & {
	addon: ".."
	parameter: imagePullSecrets: ["regcred"]
	expect: components: "vela-workflow": properties: values: {
		imagePullSecrets: [{name: "regcred"}] @exact()
	}
}

"values win over a parameter": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {replicaCount: 3, logDebug: true}}
	expect: components: "vela-workflow": properties: values: {replicaCount: 3, logDebug: true}
}

"clusters adds spokes to the hub's install, or replaces the hub when it leaves local out": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "spoke"]
	expect: application: spec: policies: [{name: "deploy-vela-workflow", properties: {clusters: ["local", "spoke"]} @exact()}] @contains()
}

"clusters with a spoke alone leaves the hub out": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["spoke"]
	expect: application: spec: policies: [{name: "deploy-vela-workflow", properties: {clusters: ["spoke"]} @exact()}] @contains()
}

"releaseName takes over another release, and the check and health follow it": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "workflow"
	expect: {
		components: "vela-workflow": properties: {
			release: name: "workflow"
			healthStatus: [{resource: {kind: "Deployment", name: "workflow-vela-workflow"}, condition: type: "Available"}]
		}
		application: spec: workflow: steps: [_, {name: "vela-workflow-existing", properties: release: "workflow"}, _]
	}
}

"flux: a HelmRepository and a HelmRelease without the chart's CRDs, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "vela-workflow": {
			type: "k8s-objects"
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: _repo
				}, {
					kind: "HelmRelease"
					spec: {
						releaseName:     "vela-workflow"
						targetNamespace: "vela-system"
						chart: spec: {chart: "vela-workflow", version: "0.8.1"}
						install: crds: "Skip"
						values: builtinDefinitions: enabled: true
					}
				}] @exact()
			}
		}
		plan: {
			scenarios: flux: true
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
		application: spec: workflow: {
			steps: [{name: "install-owners"}, {name: "vela-workflow-existing"}, {name: "deploy"}, {name: "install-ready", properties: installWith: "flux"}] @exact()
		}
	}
}

"argo: an Argo CD Application skipping the chart's CRDs and leaving the webhooks' runtime CA and failure policy, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "vela-workflow": properties: {
			objects: [{
				kind: "Application"
				spec: {
					source: {repoURL: _repo, chart: "vela-workflow", targetRevision: "0.8.1", helm: {releaseName: "vela-workflow", skipCrds: true, values: =~"enabled: true"}}
					destination: namespace: "vela-system"
					ignoreDifferences: [{
						group: "admissionregistration.k8s.io"
						kind:  "MutatingWebhookConfiguration"
						name:  "vela-workflow-admission"
						jqPathExpressions: [".webhooks[]?.clientConfig.caBundle", ".webhooks[]?.failurePolicy"]
					}, {
						group: "admissionregistration.k8s.io"
						kind:  "ValidatingWebhookConfiguration"
						name:  "vela-workflow-admission"
						jqPathExpressions: [".webhooks[]?.clientConfig.caBundle", ".webhooks[]?.failurePolicy"]
					}] @exact()
					syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true", "RespectIgnoreDifferences=true"]
				}
			}] @exact()
		}
		plan: {
			scenarios: argo: true
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"chartInstall false ships the four steps alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "vela-workflow"?: _|_
		application: spec: {
			components: [] @exact()
		}
		definitions: WorkflowStepDefinition: {
			"apply-app":       _
			"read-app":        _
			"addon-operation": _
			"chat-gpt":        _
		}
	}
}

"ships the four steps by their bare names, for WorkflowRuns and VelaUX's pipelines": test.#AddonRender & {
	addon: ".."
	expect: definitions: WorkflowStepDefinition: {
		for n in ["apply-app", "read-app", "addon-operation", "chat-gpt"] {
			(n): metadata: labels: "custom.definition.oam.dev/scope": "WorkflowRun"
		}
	}
}

"ships its check step hidden, applied ahead of the Application": test.#AddonRender & {
	addon: ".."
	expect: definitions: WorkflowStepDefinition: "vela-workflow-check": metadata: labels: "custom.definition.oam.dev/ui-hidden": "true"
}

"refuses Kubernetes below 1.33": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.32.4"}
	expect: error: =~"Kubernetes >=1\\.33\\.0"
}

// Released parameters from 0.7.3, each still taken.
"0.7.3's image maps onto the chart's image repository, as a mirror": test.#AddonRender & {
	addon: ".."
	parameter: image: "registry.example.com/oamdev/vela-workflow"
	expect: components: "vela-workflow": properties: values: {
		image: {repository: "registry.example.com/oamdev/vela-workflow", pullPolicy: "IfNotPresent"} @exact()
	}
}

"0.7.3's parameters, as an upgrade carries them, still render": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	parameter: {
		imagePullPolicy:                "Never"
		concurrentReconciles:           2
		kubeQPS:                        50
		kubeBurst:                      100
		maxWorkflowWaitBackoffTime:     60
		maxWorkflowFailedBackoffTime:   300
		maxWorkflowStepErrorRetryTimes: 10
		enableCueExpVariable:           true
		resources: {requests: {cpu: "50m", memory: "20Mi"}, limits: {cpu: "500m", memory: "1Gi"}}
	}
	expect: components: "vela-workflow": properties: values: {
		image: pullPolicy: "Never"
		concurrentReconciles: 2
		kubeClient: {qps: 50, burst: 100}
	}
}
