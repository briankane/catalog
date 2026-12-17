import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// falco/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-falco"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["rules"]
					TraitDefinition: ["exception"]
					WorkflowStepDefinition: ["runtime-check"]
				} for n in names {
					kind: k
					metadata: name: "falco-v1alpha1-\(n)"
					spec: {crate: "falco", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_crds: "https://raw.githubusercontent.com/falcosecurity/charts"

// The six CRD files of the operator chart's crds/ at 0.4.0.
_crdFiles: ["artifact.falcosecurity.dev_artifactnodes", "artifact.falcosecurity.dev_configs", "artifact.falcosecurity.dev_plugins", "artifact.falcosecurity.dev_rulesfiles", "instance.falcosecurity.dev_components", "instance.falcosecurity.dev_falcos"]

// The Job applying the operator's CRDs, before either chart, on every install and upgrade.
_crdsJob: {
	_v: *"0.4.0" | string
	_u: *_crds | string
	out: {
		name: =~"^falco-crds-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["falco-crds-access"]
		properties: {
			image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
			restart: "OnFailure"
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "CRDS", value: "\(_u)/falco-operator-\(_v)/charts/falco-operator/crds/\(_crdFiles[0]).yaml \(_u)/falco-operator-\(_v)/charts/falco-operator/crds/\(_crdFiles[1]).yaml \(_u)/falco-operator-\(_v)/charts/falco-operator/crds/\(_crdFiles[2]).yaml \(_u)/falco-operator-\(_v)/charts/falco-operator/crds/\(_crdFiles[3]).yaml \(_u)/falco-operator-\(_v)/charts/falco-operator/crds/\(_crdFiles[4]).yaml \(_u)/falco-operator-\(_v)/charts/falco-operator/crds/\(_crdFiles[5]).yaml"},
				{name: "FIELD_MANAGER", value: "falco-addon"},
			] @exact()
		}
	}
}

// What the addon writes for Falco itself, by kind and name.
_obj: {
	_kind: string
	_name: string
	out: {kind: _kind, metadata: name: _name}
}

"installs the Falco Operator 0.4.0 after a Job applies its CRDs, then Falcosidekick, then a Falco with the stable rules": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "falco-operator": {
			type: "helmchart"
			dependsOn: [=~"^falco-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "falco-operator", repoURL: "https://falcosecurity.github.io/charts", version: "0.4.0"}
				release: {name: "falco-operator", namespace: "falco"}
				options: includeCRDs: false
				healthStatus: [{resource: {kind: "Deployment", name: "falco-operator"}, condition: type: "Available"}]
				values: {
					artifactOperatorAppArmorUnconfined: true
					excludedLabels: ["app.oam.dev/*", "oam.dev/*"]
				} @exact()
			}
		}
		components: falcosidekick: {
			type: "helmchart"
			dependsOn: [=~"^falco-crds-[0-9a-f]{10}$", "falco-operator"] @exact()
			properties: {
				chart: {source: "falcosidekick", repoURL: "https://falcosecurity.github.io/charts", version: "0.14.3"}
				release: {name: "falcosidekick", namespace: "falco"}
				values: {
					fullnameOverride: "falcosidekick"
					config: {prometheus: {extralabels: "vela_app,vela_component"} @exact()} @exact()
				} @exact()
			}
		}
		components: "falco-instance": {
			type: "k8s-objects"
			dependsOn: ["falco-operator"] @exact()
			properties: {
				objects: [{
					apiVersion: "instance.falcosecurity.dev/v1alpha1"
					kind:       "Falco"
					metadata: {name: "falco", namespace: "falco", finalizers: ["foregroundDeletion"]}
					spec: {
						// The pod spec's schema needs containers, so Falco's is named even with nothing to set on it.
						podTemplateSpec: {
							spec: {
								containers: [{name: "falco"}] @exact()
								tolerations: [{key: "node-role.kubernetes.io/control-plane", operator: "Exists", effect: "NoSchedule"}]
							} @exact()
						}
					} @exact()
				}, {
					apiVersion: "artifact.falcosecurity.dev/v1alpha1"
					kind:       "Plugin"
					metadata: {name: "container", namespace: "falco"}
					spec: ociArtifact: {image: {repository: "falcosecurity/plugins/plugin/container", tag: "0.7"}, registry: name: "ghcr.io"}
				}, {
					apiVersion: "artifact.falcosecurity.dev/v1alpha1"
					kind:       "Rulesfile"
					metadata: {name: "falco-rules", namespace: "falco"}
					spec: {
						ociArtifact: {image: {repository: "falcosecurity/rules/falco-rules", tag: "5"}, registry: name: "ghcr.io"}
						priority: 50
					} @exact()
				}, {
					apiVersion: "artifact.falcosecurity.dev/v1alpha1"
					kind:       "Config"
					metadata: {name: "falco-addon", namespace: "falco"}
					spec: {
						priority: 40
						config: {
							json_output: true
							priority:    "debug"
							append_output: [{extra_fields: [
								{vela_app: "%k8s.pod.label[app.oam.dev/name]"},
								{vela_component: "%k8s.pod.label[app.oam.dev/component]"},
							]}]
							http_output: {enabled: true, url: "http://falcosidekick.falco.svc:2801/"}
						} @exact()
					} @exact()
				}] @exact()
			}
		}
		components: "crate-falco": _crateDefs
		application: spec: {
			components: [_crdsJob.out] @contains()
			policies: [
				{type: "topology", name: "deploy-falco", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "falco-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
				// Falco and its artifacts, then the sidekick, go before the operator on disable, so it can release what its
				// sidecars hold.
				{name: "falco-keep-crds", type: "garbage-collect", properties: order: "dependency"},
			] @contains()
			workflow: {
				steps: [
					{name: "install-owners"},
					{name: "deploy-deploy-falco", type: "deploy"},
					{name: "falco-ready", type: "falco-ready", timeout: "10m", properties: {namespace: "falco", policies: ["deploy-falco"]}},
					{name: "crate-falco"},
				] @exact()
			}
		}
	}
}

"the owners check reads the operator's six CRDs by name": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: {
		steps: [{
			name: "install-owners"
			properties: {
				crdNames: [
					"artifactnodes.artifact.falcosecurity.dev",
					"components.instance.falcosecurity.dev",
					"configs.artifact.falcosecurity.dev",
					"falcos.instance.falcosecurity.dev",
					"plugins.artifact.falcosecurity.dev",
					"rulesfiles.artifact.falcosecurity.dev",
				] @exact()
			}
		}] @contains()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "falco-crds-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "falco-crds", namespace: "vela-system"}
		}, {
			kind: "ClusterRole"
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
		}, {
			kind: "ClusterRoleBinding"
			subjects: [{kind: "ServiceAccount", name: "falco-crds", namespace: "vela-system"}]
		}] @exact()
	}
}

"crdsURL points the Job at a mirror": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/falco/"
	expect: application: spec: {
		components: [(_crdsJob & {_u: "https://mirror.example.com/falco"}).out] @contains()
	}
}

"refuses a version range, since the CRDs Job applies one release's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.4.0"
	expect: error:      =~"version ~0\\.4\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses a chart older than 0.4.0, the first with ArtifactNodes": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.3.1"
	expect: error:      =~"version 0\\.3\\.1 is older than 0\\.4\\.0, the oldest this addon supports"
}

"refuses an operator minor whose CRD files the addon doesn't know, naming the addon upgrade it needs": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.5.0"
	expect: error:      =~"Falco Operator chart 0\\.5\\.0 is newer than this addon knows: it applies the CRDs of chart 0\\.4 only\\. Upgrade the addon for a later chart"
}

"a patch of a known minor takes that minor's CRD files": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.4.1"
	expect: {
		components: "falco-operator": properties: chart: version: "0.4.1"
		application: spec: {
			components: [(_crdsJob & {_v: "0.4.1"}).out] @contains()
		}
	}
}

"namespace moves both releases, the Falco, its artifacts and the Falcosidekick URL": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "security"
	expect: {
		components: "falco-operator": properties: release: namespace: "security"
		components: falcosidekick: properties: release: namespace:    "security"
		components: "falco-instance": properties: objects: [
			{kind: "Falco", metadata: namespace: "security"},
			{kind: "Plugin", metadata: namespace: "security"},
			{kind: "Rulesfile", metadata: namespace: "security"},
			{kind: "Config", metadata: namespace: "security", spec: config: http_output: url: "http://falcosidekick.security.svc:2801/"},
		]
		application: spec: workflow: {
			steps: [{name: "falco-ready", properties: namespace: "security"}] @contains()
		}
	}
}

"clusters narrows the topology": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["prod-eu", "prod-us"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-falco", properties: {clusters: ["prod-eu", "prod-us"], clusterLabelSelector?: _|_}}] @contains()
	}
}

"falcoVersion pins Falco on the instance": test.#AddonRender & {
	addon: ".."
	parameter: falcoVersion: "0.44.1"
	expect: components: "falco-instance": properties: {
		objects: [{kind: "Falco", spec: version: "0.44.1"}] @contains()
	}
}

"each default rule set is a Rulesfile of its own, loaded in order, at its own tag": test.#AddonRender & {
	addon: ".."
	parameter: {
		defaultRules: {stable: true, incubating: true, sandbox: true}
		rulesVersions: {stable: "5.2.0", incubating: "6.0.1", sandbox: "6"}
	}
	expect: components: "falco-instance": properties: {
		objects: [
			(_obj & {_kind: "Falco", _name: "falco"}).out,
			(_obj & {_kind: "Plugin", _name: "container"}).out,
			{kind: "Rulesfile", metadata: name: "falco-rules", spec: {priority: 50, ociArtifact: image: {repository: "falcosecurity/rules/falco-rules", tag: "5.2.0"}}},
			{kind: "Rulesfile", metadata: name: "falco-incubating-rules", spec: {priority: 51, ociArtifact: image: {repository: "falcosecurity/rules/falco-incubating-rules", tag: "6.0.1"}}},
			{kind: "Rulesfile", metadata: name: "falco-sandbox-rules", spec: {priority: 52, ociArtifact: image: {repository: "falcosecurity/rules/falco-sandbox-rules", tag: "6"}}},
			(_obj & {_kind: "Config", _name: "falco-addon"}).out,
		] @exact()
	}
}

"no default rules at all leaves only your own": test.#AddonRender & {
	addon: ".."
	parameter: defaultRules: stable: false
	expect: components: "falco-instance": properties: {
		objects: [
			(_obj & {_kind: "Falco", _name: "falco"}).out,
			(_obj & {_kind: "Plugin", _name: "container"}).out,
			(_obj & {_kind: "Config", _name: "falco-addon"}).out,
		] @exact()
	}
}

"minPriority is Falco's priority": test.#AddonRender & {
	addon: ".."
	parameter: minPriority: "warning"
	expect: components: "falco-instance": properties: {
		objects: [{kind: "Config", metadata: name: "falco-addon", spec: config: priority: "warning"}] @contains()
	}
}

"falcoConfig is a Config of its own, over the addon's": test.#AddonRender & {
	addon: ".."
	parameter: falcoConfig: {engine: kind: "kmod", syscall_buf_size_preset: 6}
	expect: components: "falco-instance": properties: {
		objects: [{
			kind: "Config"
			metadata: {name: "falco-overrides", namespace: "falco"}
			spec: {priority: 90, config: {engine: kind: "kmod", syscall_buf_size_preset: 6} @exact()} @exact()
		}] @contains()
	}
}

"alerts off: no Falcosidekick, and Falco sends nowhere but its log": test.#AddonRender & {
	addon: ".."
	parameter: alerts: enabled: false
	expect: {
		components: falcosidekick?: _|_
		components: "falco-instance": properties: {
			objects: [{
				kind: "Config"
				metadata: name: "falco-addon"
				spec: {
					config: {
						json_output: true
						priority:    "debug"
						append_output: [_]
					} @exact()
				}
			}] @contains()
		}
	}
}

"refuses an alert output with alerts off": test.#AddonRender & {
	addon: ".."
	parameter: alerts: {enabled: false, lokiURL: "http://loki.o11y-system:3100"}
	expect: error: =~"alerts\\.lokiURL is sent by Falcosidekick, which alerts\\.enabled false turns off"
}

"refuses the UI with alerts off": test.#AddonRender & {
	addon: ".."
	parameter: {alerts: enabled: false, ui: enabled: true}
	expect: error: =~"ui shows what Falcosidekick receives, which alerts\\.enabled false turns off"
}

"alert outputs go to Falcosidekick, carrying the app and component": test.#AddonRender & {
	addon: ".."
	parameter: alerts: {
		minPriority:     "warning"
		alertmanagerURL: "http://prometheus-alertmanager.monitoring:9093"
		lokiURL:         "http://loki.o11y-system:3100"
		secret:          "falcosidekick-outputs"
	}
	expect: components: falcosidekick: properties: values: {
		config: {
			existingSecret: "falcosidekick-outputs"
			prometheus: extralabels: "vela_app,vela_component"
			// Alertmanager 0.27 dropped the v1 API the chart posts to by default.
			alertmanager: {hostport: "http://prometheus-alertmanager.monitoring:9093", endpoint: "/api/v2/alerts", minimumpriority: "warning"} @exact()
			loki: {hostport: "http://loki.o11y-system:3100", minimumpriority: "warning", extralabels: "vela_app,vela_component"} @exact()
		} @exact()
	}
}

// The UI's login: a Job copies it from vela-system, or generates one, into the chart's namespace.
"the UI runs behind a login copied or generated into its namespace, never the chart's admin:admin": test.#AddonRender & {
	addon: ".."
	parameter: ui: {enabled: true, ttl: "7d"}
	expect: {
		components: falcosidekick: properties: values: {
			webui: {
				enabled:        true
				user:           ""
				existingSecret: "falcosidekick-ui-login"
				ttl:            "7d"
			} @exact()
		}
		// The chart's Role owns the copy, so it goes with the release.
		components: "falco-operator": properties: values: {
			extraObjects: [{
				kind: "Role"
				metadata: name: "falco-admin-copy"
				rules: [{resources: ["secrets"], resourceNames: ["falcosidekick-ui-login", "falcosidekick-ui-login-generated"]}, _, _]
			}, {kind: "RoleBinding", metadata: name: "falco-admin-copy"}] @exact()
		}
		components: "falco-admin-copy-access": type: "k8s-objects"
		application: spec: {
			components: [{
				name: =~"^falco-admin-copy-[0-9a-f]{10}$"
				type: "task"
				properties: {
					env: [
						{name: "HOME"},
						{name: "SECRET", value: "falcosidekick-ui-login"},
						{name: "NAMESPACE", value: "falco"},
						{name: "ROLE", value: "falco-admin-copy"},
						{name: "KEYS", value: "FALCOSIDEKICK_UI_USER"},
						{name: "OUT", value: "/generated"},
					] @exact()
				}
			}] @contains()
		}
	}
}

"the UI's login from External Secrets, in place of the copy": test.#AddonRender & {
	addon: ".."
	parameter: {
		ui: enabled: true
		secretSource: "external-secrets"
		secretStore: name: "platform"
		uiLogin: {key: "falco/ui", property: "login"}
	}
	expect: {
		components: "falcosidekick-ui-login-secret-source": properties: objects: [{
			kind: "ExternalSecret"
			metadata: {name: "falcosidekick-ui-login", namespace: "falco"}
			spec: data: [{secretKey: "FALCOSIDEKICK_UI_USER", remoteRef: {key: "falco/ui", property: "login"}}]
		}]
		components: "falco-admin-copy-access"?: _|_
		components: "falco-operator": properties: values: extraObjects?: _|_
	}
}

"refuses External Secrets for the UI without uiLogin": test.#AddonRender & {
	addon: ".."
	parameter: {ui: enabled: true, secretSource: "external-secrets", secretStore: name: "platform"}
	expect: error: =~"secretSource external-secrets with the UI on needs uiLogin: where the UI's login lives in the store"
}

"monitoring scrapes Falco and Falcosidekick": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: {
		components: falcosidekick: properties: values: {
			serviceMonitor: enabled:  true
			prometheusRules: enabled: true
		}
		components: "falco-instance": properties: {
			objects: [{
				apiVersion: "monitoring.coreos.com/v1"
				kind:       "PodMonitor"
				metadata: {name: "falco", namespace: "falco"}
				spec: {
					selector: matchLabels: {"app.kubernetes.io/name": "falco", "app.kubernetes.io/instance": "falco"}
					podMetricsEndpoints: [{port: "web", path: "/metrics"}]
				} @exact()
			}] @contains()
		}
	}
}

"dashboards turns on Falcosidekick's Grafana ConfigMaps": test.#AddonRender & {
	addon: ".."
	parameter: dashboards: true
	expect: components: falcosidekick: properties: values: grafana: dashboards: enabled: true
}

"appArmorUnconfined false leaves the sidecar to the runtime's profile": test.#AddonRender & {
	addon: ".."
	parameter: appArmorUnconfined: false
	expect: components: "falco-operator": properties: values: artifactOperatorAppArmorUnconfined: false
}

"the Pods parameters reach the Falco pods": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: {requests: {cpu: "200m", memory: "768Mi"}, limits: memory: "2Gi"}
		nodeSelector: "kubernetes.io/os": "linux"
		tolerations: [{operator: "Exists"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "NotIn", values: ["gpu"]}]}]
		priorityClassName: "system-node-critical"
		imagePullSecrets: ["regcred"]
	}
	expect: components: "falco-instance": properties: {
		objects: [{
			kind: "Falco"
			spec: podTemplateSpec: {
				spec: {
					containers: [{name: "falco", resources: {requests: {cpu: "200m", memory: "768Mi"}, limits: memory: "2Gi"}}] @exact()
					nodeSelector: "kubernetes.io/os": "linux"
					tolerations: [{operator: "Exists"}] @exact()
					affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "NotIn", values: ["gpu"]}]}]
					priorityClassName: "system-node-critical"
					imagePullSecrets: [{name: "regcred"}]
				} @exact()
			}
		}] @contains()
	}
}

"imageRegistry and imagePullSecrets reach both charts": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/hub/", imagePullSecrets: ["regcred"], ui: enabled: true}
	expect: {
		components: "falco-operator": properties: values: {
			imageRegistry: "registry.example.com/hub"
			imagePullSecrets: [{name: "regcred"}]
		}
		components: falcosidekick: properties: values: {
			image: registry: "registry.example.com/hub"
			imagePullSecrets: ["regcred"]
			webui: {
				image: registry: "registry.example.com/hub"
				initContainer: image: registry: "registry.example.com/hub"
				redis: image: registry:         "registry.example.com/hub"
			}
		}
	}
}

"values override each chart by name, over what the parameters set": test.#AddonRender & {
	addon: ".."
	parameter: values: {
		"falco-operator": {artifactOperatorAppArmorUnconfined: false, replicaCount: 2}
		falcosidekick: {replicaCount: 3, config: prometheus: extralabels: "vela_app"}
	}
	expect: {
		components: "falco-operator": properties: values: {
			artifactOperatorAppArmorUnconfined: false
			replicaCount:                       2
			excludedLabels: ["app.oam.dev/*", "oam.dev/*"]
		}
		components: falcosidekick: properties: values: {
			replicaCount: 3
			config: prometheus: extralabels: "vela_app"
		}
	}
}

"chartInstall false installs the definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "falco-operator"?:    _|_
		components: falcosidekick?:       _|_
		components: "falco-instance"?:    _|_
		components: "falco-crds-access"?: _|_
		components: "crate-falco":        _crateDefs
		// The crate's own deploy, which KubeVela adds, and no checks or wait for a Falco the addon doesn't run.
		application: spec: workflow: {
			steps: [{name: "deploy-deploy-falco"}, {name: "deploy-addon-crates"}] @exact()
		}
	}
}

"installWith flux: a HelmRelease per chart, the instance after the operator's, then a wait for Falco": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "falco-operator": properties: objects: [
			{kind: "HelmRepository", spec: url: "https://falcosecurity.github.io/charts"},
			{kind: "HelmRelease", metadata: name: "falco-operator", spec: {releaseName: "falco-operator", targetNamespace: "falco", install: crds: "Skip"}},
		] @exact()
		components: falcosidekick: {
			dependsOn: [=~"^falco-crds-[0-9a-f]{10}$", "falco-operator"] @exact()
			properties: objects: [
				{kind: "HelmRelease", metadata: name: "falcosidekick", spec: {chart: spec: version: "0.14.3", dependsOn: [{name: "falco-operator", namespace: "vela-system"}]}},
			] @exact()
		}
		components: "falco-instance": {
			dependsOn: ["falco-operator"] @exact()
		}
		// Falco and its artifacts, then the sidekick, go before the operator on disable, so it can release what its
		// sidecars hold.
		application: spec: policies: [{name: "falco-gc-order", type: "garbage-collect", properties: order: "dependency"}] @contains()
		application: spec: workflow: {
			steps: [
				{name: "install-owners"},
				{name: "deploy-deploy-falco"},
				{name: "install-ready"},
				{name: "falco-ready"},
				{name: "crate-falco"},
			] @exact()
		}
	}
}

"installWith argo: an Application per chart, the instance after the operator's, then a wait for Falco": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "falco-operator": properties: objects: [
			{kind: "Application", metadata: name: "falco-operator", spec: source: {chart: "falco-operator", targetRevision: "0.4.0", helm: skipCrds: true}},
		] @exact()
		components: falcosidekick: {
			dependsOn: [=~"^falco-crds-[0-9a-f]{10}$", "falco-operator"] @exact()
			properties: objects: [
				{kind: "Application", metadata: name: "falcosidekick", spec: source: {chart: "falcosidekick", targetRevision: "0.14.3"}},
			] @exact()
		}
		components: "falco-instance": {
			dependsOn: ["falco-operator"] @exact()
		}
		application: spec: {
			policies: [{name: "falco-gc-order", type: "garbage-collect", properties: order: "dependency"}] @contains()
		}
	}
}

"an upgrade within 0.4 is allowed": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.4.0"
	parameter: version:          "0.4.1"
	expect: components: "falco-operator": properties: chart: version: "0.4.1"
}
