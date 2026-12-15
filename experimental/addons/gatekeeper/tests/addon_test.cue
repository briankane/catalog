import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// gatekeeper/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-gatekeeper"
	spec: components: [{
		properties: {
			objects: [
				for n in ["template", "constraint", "labels", "allow-repos", "privileged", "run-as-user"] {
					kind: "ComponentDefinition"
					metadata: name: "gatekeeper-v1alpha1-\(n)"
					spec: {crate: "gatekeeper", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

// The CRD files the Job applies for a Gatekeeper release, under the chart's crds/ at its tag.
_files: {
	"3.23": ["assign", "assignimage", "assignmetadata", "config", "configpodstatus", "connection", "connectionpodstatus", "constraintpodstatus", "constrainttemplate", "constrainttemplatepodstatus", "expansiontemplate", "expansiontemplatepodstatus", "modifyset", "mutatorpodstatus", "provider", "providerpodstatus", "syncset"]
	"3.24": ["assign", "assignimage", "assignmetadata", "audittrigger", "config", "configpodstatus", "connection", "connectionpodstatus", "constraintpodstatus", "constrainttemplate", "constrainttemplatepodstatus", "expansiontemplate", "expansiontemplatepodstatus", "modifyset", "mutatorpodstatus", "provider", "providerpodstatus", "syncset"]
}
_crds: {
	_v:   string
	_mm:  string
	_url: *"https://raw.githubusercontent.com/open-policy-agent/gatekeeper" | string
	out: [for f in _files[_mm] {"\(_url)/v\(_v)/charts/gatekeeper/crds/\(f)-customresourcedefinition.yaml"}]
}
_joined: {
	in: [...string]
	out: string
	if len(in) == 17 {out: "\(in[0]) \(in[1]) \(in[2]) \(in[3]) \(in[4]) \(in[5]) \(in[6]) \(in[7]) \(in[8]) \(in[9]) \(in[10]) \(in[11]) \(in[12]) \(in[13]) \(in[14]) \(in[15]) \(in[16])"}
	if len(in) == 18 {out: "\(in[0]) \(in[1]) \(in[2]) \(in[3]) \(in[4]) \(in[5]) \(in[6]) \(in[7]) \(in[8]) \(in[9]) \(in[10]) \(in[11]) \(in[12]) \(in[13]) \(in[14]) \(in[15]) \(in[16]) \(in[17])"}
}

// The Job applying Gatekeeper's CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^gatekeeper-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["gatekeeper-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "gatekeeper-addon"}] @exact()
	}
}

// The CRDs the chart's crds/ hold, for the owners check.
_crdNames324: [
	"assign.mutations.gatekeeper.sh",
	"assignimage.mutations.gatekeeper.sh",
	"assignmetadata.mutations.gatekeeper.sh",
	"audittriggers.audit.gatekeeper.sh",
	"configpodstatuses.status.gatekeeper.sh",
	"configs.config.gatekeeper.sh",
	"connectionpodstatuses.status.gatekeeper.sh",
	"connections.connection.gatekeeper.sh",
	"constraintpodstatuses.status.gatekeeper.sh",
	"constrainttemplatepodstatuses.status.gatekeeper.sh",
	"constrainttemplates.templates.gatekeeper.sh",
	"expansiontemplate.expansion.gatekeeper.sh",
	"expansiontemplatepodstatuses.status.gatekeeper.sh",
	"modifyset.mutations.gatekeeper.sh",
	"mutatorpodstatuses.status.gatekeeper.sh",
	"providerpodstatuses.status.gatekeeper.sh",
	"providers.externaldata.gatekeeper.sh",
	"syncsets.syncset.gatekeeper.sh",
]

// KubeVela's ResourceTrackers are cluster scoped, so no namespace selector keeps a constraint off them.
_trackers: [{name: "not-kubevela-resourcetrackers", expression: "!(request.resource.group == 'core.oam.dev' && request.resource.resource == 'resourcetrackers')"}]

_exempt: {"kubernetes.io/metadata.name": ["kube-system", "vela-system"]}

"installs the gatekeeper chart 3.24.0 into gatekeeper-system, without its CRDs, after a Job applies them": test.#AddonRender & {
	addon: ".."
	expect: {
		components: gatekeeper: {
			type: "helmchart"
			dependsOn: [=~"^gatekeeper-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "gatekeeper", repoURL: "https://open-policy-agent.github.io/gatekeeper/charts", version: "3.24.0"}
				release: {name: "gatekeeper", namespace: "gatekeeper-system"}
				options: includeCRDs: false
				values: {
					upgradeCRDs: enabled: false
					replicas: 3
					pdb?:     _|_
					validatingWebhookFailurePolicy: "Ignore"
					validatingWebhookExemptNamespacesLabels: _exempt
					mutatingWebhookExemptNamespacesLabels:   _exempt
					validatingWebhookMatchConditions: _trackers
					mutatingWebhookMatchConditions:   _trackers
					disableMutation: true
					auditInterval:   60
					image: {repository?: _|_, pullSecrets?: _|_}
					controllerManager: {
						exemptNamespaces: ["kube-system", "vela-system"]
						resources?:         _|_
						nodeSelector?:      _|_
						tolerations?:       _|_
						affinity?:          _|_
						priorityClassName?: _|_
					}
					audit: {
						resources?:         _|_
						nodeSelector?:      _|_
						tolerations?:       _|_
						affinity?:          _|_
						priorityClassName?: _|_
					}
					postInstall?:  _|_
					preUninstall?: _|_
				}
			}
		}
		components: "gatekeeper-config": {
			type: "k8s-objects"
			dependsOn: ["gatekeeper"] @exact()
			properties: objects: [{
				apiVersion: "config.gatekeeper.sh/v1alpha1"
				kind:       "Config"
				metadata: {name: "config", namespace: "gatekeeper-system"}
				spec: {
					match: [{excludedNamespaces: ["kube-system", "vela-system"], processes: ["*"]}] @exact()
					sync?: _|_
				} @exact()
			}] @exact()
		}
		components: "gatekeeper-library"?:    _|_
		components: "gatekeeper-monitoring"?: _|_
		components: "crate-gatekeeper":       _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_joined & {in: (_crds & {_v: "3.24.0", _mm: "3.24"}).out}).out}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-gatekeeper", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "gatekeeper-crds-clean-up", type: "garbage-collect"},
			] @contains()
			workflow: steps: [{
				name: "install-owners"
				properties: crdNames: _crdNames324
			}] @contains()
		}
		plan: scenarios: {flux: false, argo: false} @exact()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "gatekeeper-crds-access": properties: objects: [_, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"]}] @exact()
	}, _] @exact()
}

"3.23.x applies its 17 CRD files, without AuditTrigger's, and names 17 CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.23.1"
	expect: {
		components: gatekeeper: properties: chart: version: "3.23.1"
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_joined & {in: (_crds & {_v: "3.23.1", _mm: "3.23"}).out}).out}, _]}] @contains()
			workflow: steps: [{
				name: "install-owners"
				properties: crdNames: [for n in _crdNames324 if n != "audittriggers.audit.gatekeeper.sh" {n}]
			}] @contains()
		}
	}
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/gatekeeper/"
	expect: application: spec: components: [_crdsJob & {properties: env: [_, {value: (_joined & {in: (_crds & {_v: "3.24.0", _mm: "3.24", _url: "https://mirror.example.com/gatekeeper"}).out}).out}, _]}] @contains()
}

"refuses a chart older than 3.23.0, the oldest Gatekeeper supports": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.22.2"
	expect: error:      =~"version 3\\.22\\.2 is older than 3\\.23\\.0"
}

"refuses a chart major other than 3": test.#AddonRender & {
	addon: ".."
	parameter: version: "4.0.0"
	expect: error:      =~"version 4\\.0\\.0 is major 4: this addon has definitions for major 3"
}

"refuses a minor newer than the addon knows the CRDs of, naming the way out": test.#AddonRender & {
	addon: ".."
	parameter: version: "3.25.0"
	expect: error:      =~"Gatekeeper 3\\.25\\.0 is newer than this addon knows: it applies the CRDs of Gatekeeper 3\\.23 and 3\\.24 only\\. Upgrade the addon for a later Gatekeeper"
}

"refuses a range on any installer, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "~3.24.0"}
	expect: error: =~"version ~3\\.24\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"replicas 1 lets the always-rendered PodDisruptionBudget allow a drain": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 1
	expect: components: gatekeeper: properties: values: {
		replicas: 1
		pdb: controllerManager: minAvailable: 0
	}
}

"replicas 2 keeps the chart's PodDisruptionBudget": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: gatekeeper: properties: values: {
		replicas: 2
		pdb?:     _|_
	}
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error:       =~"replicas"
}

"failurePolicy Fail refuses matched writes while Gatekeeper is down": test.#AddonRender & {
	addon: ".."
	parameter: failurePolicy: "Fail"
	expect: components: gatekeeper: properties: values: validatingWebhookFailurePolicy: "Fail"
}

"refuses a failure policy Kubernetes doesn't know": test.#AddonRender & {
	addon: ".."
	parameter: failurePolicy: "Deny"
	expect: error: =~"Deny"
}

"excludeNamespaces reach both webhooks, the controller's exemptions and the Config": test.#AddonRender & {
	addon: ".."
	parameter: excludeNamespaces: ["kube-system", "vela-system", "monitoring"]
	expect: components: {
		gatekeeper: properties: values: {
			validatingWebhookExemptNamespacesLabels: {"kubernetes.io/metadata.name": ["kube-system", "vela-system", "monitoring"]} @exact()
			mutatingWebhookExemptNamespacesLabels: {"kubernetes.io/metadata.name": ["kube-system", "vela-system", "monitoring"]} @exact()
			controllerManager: exemptNamespaces: ["kube-system", "vela-system", "monitoring"]
		}
		"gatekeeper-config": properties: objects: [{spec: match: [{excludedNamespaces: ["kube-system", "vela-system", "monitoring"]}]}]
	}
}

"excludeNamespaces empty leaves the webhooks and the Config to the chart": test.#AddonRender & {
	addon: ".."
	parameter: excludeNamespaces: []
	expect: components: {
		gatekeeper: properties: values: {
			validatingWebhookExemptNamespacesLabels?: _|_
			mutatingWebhookExemptNamespacesLabels?:   _|_
			controllerManager: exemptNamespaces?:     _|_
			// The ResourceTrackers stay out whatever the namespaces.
			validatingWebhookMatchConditions: _trackers
		}
		"gatekeeper-config": properties: objects: [{spec: match?: _|_}]
	}
}

"refuses a namespace name Kubernetes can't take": test.#AddonRender & {
	addon: ".."
	parameter: excludeNamespaces: ["Vela_System"]
	expect: error: =~"Vela_System"
}

"library installs the picked templates once, as the addon's own, after the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: library: {
		bundles: ["pod-security-baseline"]
		templates: ["k8srequiredlabels", "k8spspprivilegedcontainer"]
	}
	expect: components: "gatekeeper-library": {
		type: "k8s-objects"
		dependsOn: [=~"^gatekeeper-crds-[0-9a-f]{10}$"] @exact()
		properties: objects: [
			for n in [
				"k8spspapparmor", "k8spspcapabilities", "k8spspforbiddensysctls", "k8spsphostfilesystem",
				"k8spsphostnamespace", "k8spsphostnetworkingports", "k8spsphostprobeslifecycle", "k8spsphostprocess",
				"k8spspprivilegedcontainer", "k8spspprocmount", "k8spspseccompv2", "k8spspselinuxv2", "k8srequiredlabels",
			] {
				apiVersion: "templates.gatekeeper.sh/v1"
				kind:       "ConstraintTemplate"
				metadata: name: n
			},
		] @exact()
	}
}

"a library template is vendored whole, Rego and CEL": test.#AddonRender & {
	addon: ".."
	parameter: library: templates: ["k8srequiredlabels"]
	expect: components: "gatekeeper-library": properties: objects: [{
		metadata: {
			name: "k8srequiredlabels"
			annotations: "metadata.gatekeeper.sh/version": "1.1.2"
		}
		spec: {
			crd: spec: names: kind: "K8sRequiredLabels"
			targets: [{
				target: "admission.k8s.gatekeeper.sh"
				code: [{engine: "K8sNativeValidation"}, {engine: "Rego", source: rego: =~"package k8srequiredlabels"}] @exact()
			}] @exact()
		}
	}] @exact()
}

"the restricted bundle installs its 15 templates": test.#AddonRender & {
	addon: ".."
	parameter: library: bundles: ["pod-security-restricted"]
	expect: components: "gatekeeper-library": properties: objects: [for i in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14] {kind: "ConstraintTemplate"}] @exact()
}

"refuses a library template the addon doesn't ship": test.#AddonRender & {
	addon: ".."
	parameter: library: templates: ["k8srequiredthings"]
	expect: error: =~"k8srequiredthings"
}

"refuses a bundle the library doesn't name": test.#AddonRender & {
	addon: ".."
	parameter: library: bundles: ["pod-security-privileged"]
	expect: error: =~"pod-security-privileged"
}

"sync lists what referential templates read": test.#AddonRender & {
	addon: ".."
	parameter: sync: [{group: "networking.k8s.io", version: "v1", kind: "Ingress"}, {version: "v1", kind: "Service"}]
	expect: components: "gatekeeper-config": properties: objects: [{spec: sync: syncOnly: [
		{group: "networking.k8s.io", version: "v1", kind: "Ingress"},
		{group: "", version: "v1", kind: "Service"},
	] @exact()}]
}

"mutation brings the mutating webhook back": test.#AddonRender & {
	addon: ".."
	parameter: mutation: true
	expect: components: gatekeeper: properties: values: disableMutation: false
}

"auditInterval sets the seconds between audits, 0 turning it off": test.#AddonRender & {
	addon: ".."
	parameter: auditInterval: 0
	expect: components: gatekeeper: properties: values: auditInterval: 0
}

"refuses a negative audit interval": test.#AddonRender & {
	addon: ".."
	parameter: auditInterval: -1
	expect: error: =~"auditInterval"
}

"monitoring adds a PodMonitor for both Deployments' metrics": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "gatekeeper-monitoring": {
		type: "k8s-objects"
		dependsOn: ["gatekeeper"] @exact()
		properties: objects: [{
			apiVersion: "monitoring.coreos.com/v1"
			kind:       "PodMonitor"
			metadata: {name: "gatekeeper", namespace: "gatekeeper-system"}
			spec: {
				selector: matchLabels: "gatekeeper.sh/system": "yes"
				podMetricsEndpoints: [{port: "metrics"}] @exact()
			}
		}] @exact()
	}
}

"resources reach the controller manager and audit": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"}
	expect: components: gatekeeper: properties: values: {
		controllerManager: resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"} @exact()
		audit: resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"} @exact()
	}
}

"pod settings reach both Deployments and the hook Jobs": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", value: "system", effect: "NoSchedule"}]
		priorityClassName: "critical"
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
	}
	expect: components: gatekeeper: properties: values: {
		for d in ["controllerManager", "audit"] {
			(d): {
				nodeSelector: pool: "system"
				tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
				priorityClassName: "critical"
				affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool"}]}]
			}
		}
		for h in ["postInstall", "preUninstall"] {
			(h): {
				nodeSelector: pool: "system"
				tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
				affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool"}]}]
			}
		}
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "gatekeeper"}]
	expect: error: =~"topologyKey"
}

"imageRegistry prefixes every image, and imagePullSecrets reach every pod": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["pull"]}
	expect: components: gatekeeper: properties: values: {
		image: {repository: "registry.example.com/openpolicyagent/gatekeeper", pullSecrets: [{name: "pull"}]}
		postInstall: {
			labelNamespace: image: {repository: "registry.example.com/openpolicyagent/gatekeeper-crds", pullSecrets: [{name: "pull"}]}
			probeWebhook: image: {repository: "registry.example.com/curlimages/curl", pullSecrets: [{name: "pull"}]}
		}
		preUninstall: deleteWebhookConfigurations: image: {repository: "registry.example.com/openpolicyagent/gatekeeper-crds", pullSecrets: [{name: "pull"}]}
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 1, values: {replicas: 2, pdb: controllerManager: minAvailable: 1}}
	expect: components: gatekeeper: properties: values: {
		replicas: 2
		pdb: controllerManager: minAvailable: 1
	}
}

"values reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: values: logDenies: true
	expect: components: gatekeeper: properties: values: {logDenies: true, replicas: 3}
}

"releaseName takes over a release of another name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "opa-gatekeeper"
	expect: components: gatekeeper: properties: release: name: "opa-gatekeeper"
}

// Gatekeeper's cert rotator writes the webhooks' caBundle and the serving certificate's Secret.
_ignored: [
	{group: "admissionregistration.k8s.io", kind: "ValidatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
	{group: "admissionregistration.k8s.io", kind: "MutatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
	{group: "", kind: "Secret", name: "gatekeeper-webhook-server-cert", jqPathExpressions: [".data"]},
]

"flux: a HelmRelease that skips the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: gatekeeper: {
			type: "k8s-objects"
			dependsOn: [=~"^gatekeeper-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://open-policy-agent.github.io/gatekeeper/charts"
			}, {
				kind: "HelmRelease"
				metadata: name: "gatekeeper"
				spec: {
					targetNamespace: "gatekeeper-system"
					chart: spec: {chart: "gatekeeper", version: "3.24.0"}
					install: crds: "Skip"
					values: upgradeCRDs: enabled: false
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: {
			scenarios: flux: true
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"argo: an Argo CD Application that skips the CRDs and ignores what the cert rotator writes": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: gatekeeper: {
			dependsOn: [=~"^gatekeeper-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "Application"
				metadata: name: "gatekeeper"
				spec: {
					source: {repoURL: "https://open-policy-agent.github.io/gatekeeper/charts", chart: "gatekeeper", targetRevision: "3.24.0", helm: skipCrds: true}
					destination: namespace: "gatekeeper-system"
					ignoreDifferences: _ignored
					syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true", "RespectIgnoreDifferences=true"] @exact()
				}
			}] @exact()
		}
		plan: {
			scenarios: argo: true
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"chartInstall false ships the definitions alone": test.#AddonRender & {
	addon: ".."
	parameter: {chartInstall: false, library: templates: ["k8srequiredlabels"], monitoring: true}
	expect: {
		components: "crate-gatekeeper": _crateDefs
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "gatekeeper-crds-clean-up"}] @contains() @not()
		}
		components: "gatekeeper-crds-access"?: _|_
		components: gatekeeper?:               _|_
		components: "gatekeeper-config"?:      _|_
		components: "gatekeeper-library"?:     _|_
		components: "gatekeeper-monitoring"?:  _|_
		plan: scenarios: {flux: false, argo: false}
	}
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-gatekeeper", properties: {clusters: ["local"], clusterLabelSelector?: _|_}}] @contains()
}
