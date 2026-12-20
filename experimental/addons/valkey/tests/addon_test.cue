import "vela/test"

_a: addon: ".."

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// valkey/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-valkey"
	spec: components: [{
		properties: {
			objects: [
				for n in ["cluster", "user"] {
					kind: "ComponentDefinition"
					metadata: name: "valkey-v1alpha1-\(n)"
					spec: {crate: "valkey", apiVersion: "v1alpha1"}
				},
				{kind: "TraitDefinition", metadata: name: "valkey-v1alpha1-scheduled-backup", spec: {crate: "valkey", apiVersion: "v1alpha1"}},
				{kind: "WorkflowStepDefinition", metadata: name: "valkey-v1alpha1-backup", spec: {crate: "valkey", apiVersion: "v1alpha1"}},
				{kind: "SourceDefinition", metadata: name: "valkey-v1alpha1-connection", spec: {crate: "valkey", apiVersion: "v1alpha1"}},
			] @contains()
		}
	}]
}]

_plurals: ["valkeybackups", "valkeyglobals", "valkeys", "valkeyscheduledbackups", "valkeystreamgroups", "valkeyusers"]
_crdNames: [for p in _plurals {"\(p).hyperspike.io"}]
_urls: {
	v:   *"0.5.4" | string
	url: *"https://raw.githubusercontent.com/hyperspike/valkey-operator" | string
	out: "\(url)/v\(v)/config/crd/bases/hyperspike.io_valkeybackups.yaml \(url)/v\(v)/config/crd/bases/hyperspike.io_valkeyglobals.yaml \(url)/v\(v)/config/crd/bases/hyperspike.io_valkeys.yaml \(url)/v\(v)/config/crd/bases/hyperspike.io_valkeyscheduledbackups.yaml \(url)/v\(v)/config/crd/bases/hyperspike.io_valkeystreamgroups.yaml \(url)/v\(v)/config/crd/bases/hyperspike.io_valkeyusers.yaml"
}

// The Job applying the operator's CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	v:   *"0.5.4" | string
	url: *"https://raw.githubusercontent.com/hyperspike/valkey-operator" | string
	out: {
		name: =~"^valkey-crds-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["valkey-crds-access"]
		properties: env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: (_urls & {"v": v, "url": url}).out}, {name: "FIELD_MANAGER", value: "valkey-addon"}] @exact()
	}
}

_args: ["--metrics-bind-address=:8443", "--leader-elect", "--health-probe-bind-address=:8081", "--install-crds=false"]

// The marker's admission policy per kind, and a binding per namespace and kind.
_guardObjects: {
	ns: [...string]
	out: [
		for p in ["valkeys", "valkeyusers"] {kind: "ValidatingAdmissionPolicy", metadata: name: "valkey-in-use-\(p)"},
		for p in ["valkeys", "valkeyusers"] for n in ns {
			kind: "ValidatingAdmissionPolicyBinding"
			metadata: name: "valkey-in-use-\(p)-\(n)"
			spec: {
				policyName: "valkey-in-use-\(p)"
				validationActions: ["Deny"]
				paramRef: {namespace: n, selector: {}, parameterNotFoundAction: "Allow"} @exact()
				matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "valkey-system"
			}
		},
	]
}

// --- the install ---

"installs valkey-operator 0.5.4 into valkey-system, working in valkey alone, after a Job applies its CRDs": test.#AddonRender & _a & {
	expect: {
		components: "valkey": {
			type: "helmchart"
			dependsOn: [=~"^valkey-crds-[0-9a-f]{10}$", "valkey-namespace"] @exact()
			properties: {
				chart: {source: "valkey-operator", repoURL: "https://hyperspike.github.io/valkey-operator", version: "0.5.4"}
				release: {name: "valkey", namespace: "valkey-system"}
				options: includeCRDs: false
				values: {
					fullnameOverride: "valkey-operator"
					watchNamespaces: ["valkey"] @exact()
					controllerManager: {
						replicas: 1
						manager: {
							args:        _args @exact()
							resources?:  _|_
							image?:      _|_
						}
						nodeSelector?:     _|_
						tolerations?:      _|_
						imagePullSecrets?: _|_
					}
					monitoring: enabled: false
					config: {exporterImage: "ghcr.io/hyperspike/valkey-sidecar:v0.5.4"} @exact()
				} @exact()
			}
		}
		components: "valkey-namespace": properties: objects: [{
			kind: "Namespace"
			metadata: {name: "valkey", labels: {
				"pod-security.kubernetes.io/enforce": "baseline"
				"pod-security.kubernetes.io/audit":   "restricted"
				"pod-security.kubernetes.io/warn":    "restricted"
			} @exact()}
		}] @exact()
		components: "valkey-in-use-guard": {
			dependsOn: ["valkey", "valkey-crds-access", =~"^valkey-crds-"] @exact()
			properties: objects: (_guardObjects & {ns: ["valkey"]}).out @exact()
		}
		components: "valkey-in-use": {
			dependsOn: ["valkey-in-use-guard", "valkey", "valkey-crds-access", =~"^valkey-crds-"] @exact()
			properties: objects: [{kind: "ConfigMap", metadata: {name: "valkey-in-use", namespace: "valkey-system"}}] @exact()
		}
		components: "crate-valkey": _crateDefs
		application: spec: {
			components: [
				{name: "valkey-namespace"},
				{name: "valkey"},
				{name: "valkey-crds-access"},
				(_crdsJob & {}).out,
				{name: "valkey-in-use-guard"},
				{name: "valkey-in-use"},
				{name: "valkey-migrations"},
				{name: "valkey-guard-access"},
				{name: =~"^guard-"},
				{name: "valkey-verify-access"},
				{name: =~"^verify-"},
				{name: "crate-valkey"},
			] @exact()
			policies: [
				{type: "topology", name: "deploy-valkey", properties: clusters: ["local"] @exact()},
				{type: "override", name: "valkey-deploy", properties: selector: ["valkey-namespace", "valkey", "valkey-crds-access", =~"^valkey-crds-", "valkey-in-use-guard", "valkey-in-use"] @exact()},
				{type: "garbage-collect", name: "valkey-keep", properties: {
					order: "dependency"
					rules: [{selector: {componentNames: ["valkey-namespace"], resourceTypes: ["Namespace"]}, strategy: "never"}] @exact()
				}},
				{type: "take-over", name: "valkey-namespace-take-over", properties: rules: [{selector: {componentNames: ["valkey-namespace"], resourceTypes: ["Namespace"]}}] @exact()},
				{name: "valkey-crds-clean-up", type: "garbage-collect"},
			] @contains()
			workflow: steps: [
				{name: "install-owners", properties: crdNames: _crdNames @exact()},
				{name: "guard", type: "deploy"},
				{name: "guard-clean-up", type: "valkey-install-check"},
				{name: "deploy", type: "deploy", properties: policies: ["deploy-valkey", "valkey-deploy"] @exact()},
				{name: "verify", type: "deploy"},
				{name: "verify-clean-up", type: "valkey-install-check"},
				{name: "crate-valkey"},
			] @exact()
		}
		plan: scenarios: {flux: false, argo: false} @exact()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & _a & {
	expect: components: "valkey-crds-access": properties: objects: [_, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"]}] @exact()
	}, _] @exact()
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & _a & {
	parameter: crdsURL: "https://mirror.example.com/valkey-operator/"
	expect: application: spec: components: [(_crdsJob & {url: "https://mirror.example.com/valkey-operator"}).out] @contains()
}

"a later 0.5 patch applies that release's CRDs": test.#AddonRender & _a & {
	parameter: version: "0.5.9"
	expect: {
		components: "valkey": properties: chart: version: "0.5.9"
		application: spec: components: [(_crdsJob & {v: "0.5.9"}).out] @contains()
	}
}

"refuses a chart older than 0.5.4, the first that scopes the operator with Roles alone": test.#AddonRender & _a & {
	parameter: version: "0.5.3"
	expect: error:      =~"version 0\\.5\\.3 is older than 0\\.5\\.4"
}

"refuses an operator minor newer than the addon knows the CRDs of, naming the way out": test.#AddonRender & _a & {
	parameter: version: "0.6.0"
	expect: error:      =~"valkey-operator 0\\.6\\.0 is newer than this addon knows: it applies the CRDs of operator 0\\.5 only"
}

"refuses a major other than 0": test.#AddonRender & _a & {
	parameter: version: "1.0.0"
	expect: error:      =~"version 1\\.0\\.0 is major 1: this addon has definitions for major 0"
}

"refuses a range, since the CRDs come from one release": test.#AddonRender & _a & {
	parameter: version: "~0.5.4"
	expect: error:      _
}

"refuses a version that isn't one": test.#AddonRender & _a & {
	parameter: version: "latest"
	expect: error:      _
}

// --- namespaces ---

"namespaces lists more, each with a Role binding from the chart, an in-use binding and the guard's read": test.#AddonRender & _a & {
	parameter: namespaces: ["valkey", "payments"]
	expect: {
		components: "valkey": properties: values: watchNamespaces: ["valkey", "payments"] @exact()
		components: "valkey-in-use-guard": properties: objects: (_guardObjects & {ns: ["valkey", "payments"]}).out @exact()
		components: "valkey-guard-access": properties: objects: [{
			kind: "ClusterRole"
			rules: [
				{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
				{apiGroups: [""], resources: ["namespaces"], resourceNames: ["payments"] @exact(), verbs: ["get"]},
			] @exact()
		}] @contains()
		application: spec: components: [{name: =~"^guard-", properties: cmd: [_, _, _, _, _, _, #"{"namespace":"valkey-system","installWith":"vela","namespaces":["payments"],"release":"valkey"}"#]}] @contains()
	}
}

"namespaces without valkey makes no valkey namespace and keeps none": test.#AddonRender & _a & {
	parameter: namespaces: ["payments"]
	expect: {
		components: "valkey-namespace"?: _|_
		components: "valkey": dependsOn: [=~"^valkey-crds-"] @exact()
		application: spec: policies: [{name: "valkey-namespace-take-over"}] @contains() @not()
	}
}

"namespaces * works everywhere through the chart's ClusterRole, with no in-use guard a binding can't express": test.#AddonRender & _a & {
	parameter: namespaces: ["*"]
	expect: {
		components: "valkey": properties: values: watchNamespaces: [] @exact()
		components: "valkey-in-use-guard"?: _|_
		components: "valkey-in-use": dependsOn: ["valkey", "valkey-crds-access", =~"^valkey-crds-"] @exact()
		components: "valkey-namespace"?: _|_
	}
}

"refuses * beside other namespaces": test.#AddonRender & _a & {
	parameter: namespaces: ["*", "valkey"]
	expect: error: =~"namespaces lists .{1,8} beside other namespaces"
}

"refuses the operator's own namespace": test.#AddonRender & _a & {
	parameter: namespaces: ["valkey-system"]
	expect: error: =~"namespaces lists valkey-system, the operator's own namespace"
}

"refuses a namespace listed twice": test.#AddonRender & _a & {
	parameter: namespaces: ["valkey", "payments", "valkey"]
	expect: error: =~"namespaces lists valkey twice"
}

"refuses no namespaces": test.#AddonRender & _a & {
	parameter: namespaces: []
	expect: error: _
}

"refuses a namespace name Kubernetes can't take": test.#AddonRender & _a & {
	parameter: namespaces: ["Payments"]
	expect: error: _
}

// --- the operator's pods ---

"replicas, resources, node selector, tolerations and pull secrets reach the operator": test.#AddonRender & _a & {
	parameter: {
		replicas: 2
		resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"}
		nodeSelector: "kubernetes.io/os": "linux"
		tolerations: [{key: "dedicated", value: "data", effect: "NoSchedule"}]
		imagePullSecrets: ["mirror"]
	}
	expect: components: "valkey": properties: values: controllerManager: {
		replicas: 2
		manager: resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"} @exact()
		nodeSelector: {"kubernetes.io/os": "linux"} @exact()
		tolerations: [{key: "dedicated", operator: "Equal", value: "data", effect: "NoSchedule"}] @exact()
		imagePullSecrets: [{name: "mirror"}] @exact()
	}
}

"refuses no replicas": test.#AddonRender & _a & {
	parameter: replicas: 0
	expect: error: _
}

"the sidecar, which runs backups, matches the operator's version, not the chart's stale default": test.#AddonRender & _a & {
	expect: components: "valkey": properties: values: config: {exporterImage: "ghcr.io/hyperspike/valkey-sidecar:v0.5.4"} @exact()
}

"imageRegistry prefixes the operator, its metrics sidecar and its default Valkey": test.#AddonRender & _a & {
	parameter: imageRegistry: "registry.example.com/"
	expect: components: "valkey": properties: values: {
		controllerManager: manager: image: {repository: "registry.example.com/hyperspike/valkey-operator"} @exact()
		config: {exporterImage: "registry.example.com/hyperspike/valkey-sidecar:v0.5.4", valkeyImage: "registry.example.com/hyperspike/valkey:9.2.1"} @exact()
	}
}

"monitoring turns on the chart's ServiceMonitor and alerts": test.#AddonRender & _a & {
	parameter: monitoring: true
	expect: components: "valkey": properties: values: monitoring: enabled: true
}

"values win over a parameter's mapping": test.#AddonRender & _a & {
	parameter: {replicas: 2, values: controllerManager: replicas: 3}
	expect: components: "valkey": properties: values: controllerManager: replicas: 3
}

"values reach the chart where no parameter goes": test.#AddonRender & _a & {
	parameter: values: config: maxConcurrentUpgrades: "2"
	expect: components: "valkey": properties: values: config: maxConcurrentUpgrades: "2"
}

// --- installers and clusters ---

"flux: a HelmRelease that skips the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: {
		plan: scenarios: {flux: true, argo: false} @exact()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		application: spec: workflow: steps: [{name: "install-ready", properties: installWith: "flux"}, {name: "verify"}, {name: "verify-clean-up"}] @contains()
	}
}

"argo: an Argo CD Application that skips the CRDs, needing argocd 1": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: {
		plan: scenarios: {flux: false, argo: true} @exact()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the definitions alone": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: {
		components: "crate-valkey": _crateDefs
		components: "valkey-operator"?:     _|_
		components: "valkey-namespace"?:    _|_
		components: "valkey-in-use"?:       _|_
		components: "valkey-in-use-guard"?: _|_
		application: spec: policies: [{name: "valkey-deploy"}] @contains() @not()
	}
}

"named clusters replace the hub": test.#AddonRender & _a & {
	parameter: clusters: ["spoke-1", "spoke-2"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-valkey", properties: clusters: ["spoke-1", "spoke-2"] @exact()}] @contains()
}

"the plan enables neither installer's addon on vela": test.#AddonRender & _a & {
	expect: plan: dependencies: [{name: "fluxcd"}] @contains() @not()
}
