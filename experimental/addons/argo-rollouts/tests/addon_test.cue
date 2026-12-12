import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// argo-rollouts/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-argo-rollouts"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					TraitDefinition: ["rollout"]
					ComponentDefinition: ["analysis-template"]
					WorkflowStepDefinition: ["promote", "abort", "wait", "analysis"]
				} for n in names {
					kind: k
					metadata: name: "argo-rollouts-v1alpha1-\(n)"
					spec: {crate: "argo-rollouts", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_plugin: "ghcr.io/argoproj-labs/rollouts-plugin-trafficrouter-gatewayapi"

"installs argo-rollouts 2.43.12 into argo-rollouts, CRDs kept, one controller, no dashboard and no plugins": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "argo-rollouts": {
			type: "helmchart"
			properties: {
				chart: {source: "argo-rollouts", repoURL: "https://argoproj.github.io/argo-helm", version: "2.43.12"}
				release: {name: "argo-rollouts", namespace: "argo-rollouts"}
				values: {
					fullnameOverride: "argo-rollouts"
					installCRDs:      true
					keepCRDs:         true
					controller: {
						replicas: 1
						pdb: enabled: false
						metrics: {enabled: false, serviceMonitor: enabled: false}
						initContainers?:        _|_
						volumes?:               _|_
						volumeMounts?:          _|_
						trafficRouterPlugins?:  _|_
						metricProviderPlugins?: _|_
						resources?:             _|_
						nodeSelector?:          _|_
						image?:                 _|_
					}
					dashboard: {enabled: false, readonly: true, pdb?: _|_}
					imagePullSecrets?: _|_
				}
			}
		}
		components: "crate-argo-rollouts": _crateDefs
		application: spec: {
			policies: [
				{type: "topology", name: "deploy-argo-rollouts", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{type: "garbage-collect", name: "argo-rollouts-keep-crds"},
			] @contains()
		}
	}
}

"deploys the chart to every cluster, and the resource tree rules to the hub": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "deploy-argo-rollouts"
			type: "topology"
			properties: clusterLabelSelector: {}
		}, {
			name: "deploy-argo-rollouts-hub"
			type: "topology"
			properties: clusters: ["local"]
		}, {
			name: "argo-rollouts-chart"
			type: "override"
			properties: selector: ["argo-rollouts"]
		}, {
			name: "argo-rollouts-hub"
			type: "override"
			properties: selector: ["argo-rollouts-topology"]
		}] @contains()
		workflow: steps: [{
			name: "install-owners"
			type: "argo-rollouts-install-check"
		}, {
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-argo-rollouts", "argo-rollouts-chart"]
		}, {
			name: "deploy-hub"
			type: "deploy"
			properties: policies: ["deploy-argo-rollouts-hub", "argo-rollouts-hub"]
		}, {
			name: "crate-argo-rollouts"
			type: "apply-component"
		}]
	}
}

"the resource tree rules show a Rollout's ReplicaSets, analysis runs and experiments": test.#AddonRender & {
	addon: ".."
	expect: components: "argo-rollouts-topology": {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {
				name:      "argo-rollouts-topology"
				namespace: "vela-system"
				labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "json"}
			}
			data: rules: #"[{"parentResourceType":{"group":"argoproj.io","kind":"Rollout"},"childrenResourceType":[{"apiVersion":"apps/v1","kind":"ReplicaSet"},{"apiVersion":"argoproj.io/v1alpha1","kind":"AnalysisRun"},{"apiVersion":"argoproj.io/v1alpha1","kind":"Experiment"}]},{"parentResourceType":{"group":"argoproj.io","kind":"Experiment"},"childrenResourceType":[{"apiVersion":"apps/v1","kind":"ReplicaSet"},{"apiVersion":"argoproj.io/v1alpha1","kind":"AnalysisRun"}]},{"parentResourceType":{"group":"argoproj.io","kind":"AnalysisRun"},"childrenResourceType":[{"apiVersion":"batch/v1","kind":"Job"}]}]"#
		}]
	}
}

"clusters names where the chart goes, and the tree rules stay on the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["prod-east", "prod-west"]
	expect: application: spec: {
		policies: [{
			name: "deploy-argo-rollouts"
			properties: {clusters: ["prod-east", "prod-west"], clusterLabelSelector?: _|_}
		}, {
			name: "deploy-argo-rollouts-hub"
			properties: clusters: ["local"]
		}] @contains()
	}
}

"an older chart in major 2": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.43.0"
	expect: components: "argo-rollouts": properties: chart: version: "2.43.0"
}

"a range within major 2": test.#AddonRender & {
	addon: ".."
	parameter: version: "^2.43.0"
	expect: components: "argo-rollouts": properties: chart: version: "^2.43.0"
}

"refuses a chart older than 2.43.0, which runs Argo Rollouts 1.9": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.42.0"
	expect: error:      =~"version 2\\.42\\.0 is older than 2\\.43\\.0"
}

"refuses a chart major the definitions weren't written for": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.0.0"
	expect: error:      =~"3\\.0\\.0"
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "delivery"
	expect: components: "argo-rollouts": properties: release: namespace: "delivery"
}

"replicas reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: "argo-rollouts": properties: values: controller: replicas: 2
}

"highAvailability adds the controller's PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: {highAvailability: true, replicas: 2}
	expect: components: "argo-rollouts": properties: values: {
		controller: pdb: {enabled: true, minAvailable: 1}
		dashboard: pdb?: _|_
	}
}

"highAvailability with the dashboard gives it a PodDisruptionBudget too": test.#AddonRender & {
	addon: ".."
	parameter: {highAvailability: true, replicas: 2, dashboard: true}
	expect: components: "argo-rollouts": properties: values: dashboard: pdb: {enabled: true, minAvailable: 1}
}

"refuses highAvailability over one replica": test.#AddonRender & {
	addon: ".."
	parameter: highAvailability: true
	expect: error:               =~"highAvailability needs replicas of 2 or more"
}

"monitoring turns on the metrics Service and a ServiceMonitor": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "argo-rollouts": properties: values: controller: metrics: {enabled: true, serviceMonitor: enabled: true}
}

"dashboard runs read-only by default": test.#AddonRender & {
	addon: ".."
	parameter: dashboard: true
	expect: components: "argo-rollouts": properties: values: dashboard: {enabled: true, readonly: true}
}

"dashboardReadOnly false lets the dashboard promote and abort": test.#AddonRender & {
	addon: ".."
	parameter: {dashboard: true, dashboardReadOnly: false}
	expect: components: "argo-rollouts": properties: values: dashboard: {enabled: true, readonly: false}
}

"gatewayAPI copies the plugin into the controller from its image, and loads it from there": test.#AddonRender & {
	addon: ".."
	parameter: gatewayAPI: true
	expect: components: "argo-rollouts": properties: values: controller: {
		initContainers: [{
			name:  "gateway-api-plugin"
			image: "\(_plugin):v0.18.0"
			command: ["/bin/sh", "-c", "cp /bin/rollouts-plugin-trafficrouter-gatewayapi /plugins/"]
			volumeMounts: [{name: "plugins", mountPath: "/plugins"}]
			securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, runAsNonRoot: true, capabilities: drop: ["ALL"]}
		}] @exact()
		volumes: [{name: "plugins", emptyDir: {}}] @exact()
		volumeMounts: [{name: "plugins", mountPath: "/plugins"}] @exact()
		trafficRouterPlugins: [{name: "argoproj-labs/gatewayAPI", location: "file:///plugins/rollouts-plugin-trafficrouter-gatewayapi"}] @exact()
	}
}

"gatewayAPIPluginVersion picks the plugin image": test.#AddonRender & {
	addon: ".."
	parameter: {gatewayAPI: true, gatewayAPIPluginVersion: "v0.17.0"}
	expect: components: "argo-rollouts": properties: values: controller: initContainers: [{image: "\(_plugin):v0.17.0"}]
}

"refuses a plugin version that isn't a tag": test.#AddonRender & {
	addon: ".."
	parameter: {gatewayAPI: true, gatewayAPIPluginVersion: "latest"}
	expect: error: =~"latest"
}

"more traffic router plugins load after the Gateway API one": test.#AddonRender & {
	addon: ".."
	parameter: {
		gatewayAPI: true
		trafficRouterPlugins: [{name: "argoproj-labs/contour", location: "https://example.com/contour-plugin-linux-amd64", sha256: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}]
	}
	expect: components: "argo-rollouts": properties: values: controller: {
		trafficRouterPlugins: [
			{name: "argoproj-labs/gatewayAPI"},
			{name: "argoproj-labs/contour", location: "https://example.com/contour-plugin-linux-amd64", sha256: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"},
		] @exact()
	}
}

"traffic router plugins without the Gateway API one": test.#AddonRender & {
	addon: ".."
	parameter: trafficRouterPlugins: [{name: "argoproj-labs/contour", location: "file:///plugins/contour"}]
	expect: components: "argo-rollouts": properties: values: controller: {
		trafficRouterPlugins: [{name: "argoproj-labs/contour", location: "file:///plugins/contour"}] @exact()
		initContainers?: _|_
	}
}

"metric provider plugins reach the controller": test.#AddonRender & {
	addon: ".."
	parameter: metricProviderPlugins: [{name: "argoproj-labs/sample-prometheus", location: "https://example.com/metric-plugin-linux-amd64"}]
	expect: components: "argo-rollouts": properties: values: controller: {
		metricProviderPlugins: [{name: "argoproj-labs/sample-prometheus", location: "https://example.com/metric-plugin-linux-amd64"}] @exact()
	}
}

"refuses a plugin with no owner in its name": test.#AddonRender & {
	addon: ".."
	parameter: trafficRouterPlugins: [{name: "contour", location: "file:///plugins/contour"}]
	expect: error: =~"contour"
}

"refuses a plugin location the controller can't load": test.#AddonRender & {
	addon: ".."
	parameter: metricProviderPlugins: [{name: "a/b", location: "s3://bucket/plugin"}]
	expect: error: =~"s3://bucket/plugin"
}

"resources reach the controller alone": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: {cpu: "100m", memory: "256Mi"}
	expect: components: "argo-rollouts": properties: values: {
		controller: resources: requests: {cpu: "100m", memory: "256Mi"}
		dashboard: resources?: _|_
	}
}

"pod settings reach the controller and the dashboard": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: nodeAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 50, preference: matchExpressions: [{key: "pool", operator: "In", values: ["platform"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	_p: {
		nodeSelector: pool: "platform"
		tolerations: [{key: "platform", operator: "Exists"}]
		affinity: nodeAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 50}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: "argo-rollouts": properties: values: {controller: _p, dashboard: _p}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "x"}]
	expect: error: =~"topologyKey"
}

"imageRegistry reaches the controller, the dashboard and the plugin; imagePullSecrets every pod": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-creds"], gatewayAPI: true}
	expect: components: "argo-rollouts": properties: values: {
		controller: {
			image: registry: "registry.example.com"
			initContainers: [{image: "registry.example.com/argoproj-labs/rollouts-plugin-trafficrouter-gatewayapi:v0.18.0"}]
		}
		dashboard: image: registry: "registry.example.com"
		imagePullSecrets: [{name: "mirror-creds"}]
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {dashboard: true, values: dashboard: readonly: false}
	expect: components: "argo-rollouts": properties: values: dashboard: {enabled: true, readonly: false}
}

"values reach the chart where no parameter goes, and can drop the CRDs' keep": test.#AddonRender & {
	addon: ".."
	parameter: values: {keepCRDs: false, controller: logging: level: "debug"}
	expect: components: "argo-rollouts": properties: values: {keepCRDs: false, controller: {logging: level: "debug", replicas: 1}}
}

"flux: a HelmRelease of the chart, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "argo-rollouts": {
			type: "k8s-objects"
			properties: {
				objects: [{
					kind: "HelmRepository"
					spec: url: "https://argoproj.github.io/argo-helm"
				}, {
					kind: "HelmRelease"
					metadata: name: "argo-rollouts"
					spec: {
						targetNamespace: "argo-rollouts"
						chart: spec: {chart: "argo-rollouts", version: "2.43.12"}
						values: {fullnameOverride: "argo-rollouts", keepCRDs: true}
					}
				}] @exact()
			}
		}
		plan: {
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"argo: an Argo CD Application of the chart, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "argo-rollouts": properties: {
			objects: [{
				kind: "Application"
				metadata: name: "argo-rollouts"
				spec: {
					source: {repoURL: "https://argoproj.github.io/argo-helm", chart: "argo-rollouts", targetRevision: "2.43.12", helm: values: =~"fullnameOverride: argo-rollouts"}
					destination: namespace: "argo-rollouts"
				}
			}] @exact()
		}
		plan: {
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"chartInstall false ships the definitions and the tree rules alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: {
			"crate-argo-rollouts": _crateDefs
			"argo-rollouts-topology": type: "k8s-objects"
			"argo-rollouts"?: _|_
		}
		application: spec: {
			components: [{type: "helmchart"}] @contains() @not()
			policies: [{name: "argo-rollouts-keep-crds"}] @contains() @not()
			workflow: steps: [{name: "deploy-hub"}, {name: "crate-argo-rollouts", type: "apply-component"}]
		}
	}
}

"the chart is refused below Kubernetes 1.32": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.31.4"}
	expect: error: =~"Kubernetes >=1\\.32\\.0; the cluster is v1\\.31\\.4"
}

"chartInstall false installs the definitions alone below Kubernetes 1.32": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	facts: {vela: "v1.12.0", kubernetes: "v1.31.4"}
	expect: plan: scenarios: "argo-rollouts-chart": false
}

"the rollout trait goes on Deployments, and refuses beside a trait setting the Deployment's replicas": test.#AddonRender & {
	addon: ".."
	expect: components: "crate-argo-rollouts": properties: objects: [{
		spec: components: [{
			properties: {
				objects: [{
					kind: "TraitDefinition"
					metadata: name: "argo-rollouts-v1alpha1-rollout"
					spec: {
						appliesToWorkloads: ["deployments.apps"]
						conflictsWith: ["scaler", "hpa", "cpuscaler", "keda-v1alpha1-autoscaler", "keda-v1alpha1-http-autoscaler", "keda-auto-scaler"] @contains()
					}
				}] @contains()
			}
		}]
	}]
}

"the rollout trait refuses beside a Kruise Rollout trait, since both would take the Deployment's rollout": test.#AddonRender & {
	addon: ".."
	expect: components: "crate-argo-rollouts": properties: objects: [{
		spec: components: [{
			properties: {
				objects: [{
					kind: "TraitDefinition"
					metadata: name: "argo-rollouts-v1alpha1-rollout"
					spec: conflictsWith: ["kruise-rollout-v1alpha1-rollout", "kruise-rollout", "rolling-release"] @contains()
				}] @contains()
			}
		}]
	}]
}
