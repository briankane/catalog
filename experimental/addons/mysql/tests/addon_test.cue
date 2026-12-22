import "vela/test"

_a: addon: ".."

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// mysql/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-mysql"
	spec: components: [{
		properties: objects: [
			{kind: "ComponentDefinition", metadata: name: "mysql-v1alpha1-cluster", spec: {crate: "mysql", apiVersion: "v1alpha1"}},
			{kind: "WorkflowStepDefinition", metadata: name: "mysql-v1alpha1-backup", spec: {crate: "mysql", apiVersion: "v1alpha1"}},
			{kind: "WorkflowStepDefinition", metadata: name: "mysql-v1alpha1-restore", spec: {crate: "mysql", apiVersion: "v1alpha1"}},
			{kind: "SourceDefinition", metadata: name: "mysql-v1alpha1-connection", spec: {crate: "mysql", apiVersion: "v1alpha1"}},
		] @contains()
	}]
}]

_repo: "https://raw.githubusercontent.com/percona/percona-server-mysql-operator"
_crdNames: ["perconaservermysqlbackups.ps.percona.com", "perconaservermysqlclustersets.ps.percona.com", "perconaservermysqlrestores.ps.percona.com", "perconaservermysqls.ps.percona.com"]

// The Job applying the operator's CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	v:   *"1.3.0" | string
	url: *_repo | string
	out: {
		name: =~"^mysql-crds-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["mysql-crds-access"]
		properties: env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: "\(url)/v\(v)/deploy/crd.yaml"}, {name: "FIELD_MANAGER", value: "mysql-addon"}] @exact()
	}
}

_binding: {
	ns: string
	out: {
		kind: "RoleBinding"
		metadata: {name: "mysql-operator", namespace: ns}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "mysql-operator"} @exact()
		subjects: [{kind: "ServiceAccount", name: "mysql-operator", namespace: "mysql-system"}] @exact()
	}
}

// The marker's binding in each namespace.
_inUse: {
	ns: string
	out: {
		kind: "ValidatingAdmissionPolicyBinding"
		metadata: name: "mysql-in-use-\(ns)"
		spec: {
			policyName: "mysql-in-use"
			validationActions: ["Deny"]
			paramRef: {namespace: ns, selector: {}, parameterNotFoundAction: "Allow"} @exact()
			matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "mysql-system"
		}
	}
}
_protection: [
	{kind: "ValidatingAdmissionPolicy", metadata: name: "mysql-deletion-protection"},
	{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "mysql-deletion-protection"},
]

// --- the install ---

"installs the operator 1.3.0 into mysql-system, working in mysql alone, after a Job applies its CRDs": test.#AddonRender & _a & {
	expect: {
		components: "mysql": {
			type: "helmchart"
			dependsOn: [=~"^mysql-crds-[0-9a-f]{10}$", "mysql-rbac"] @exact()
			properties: {
				chart: {source: "ps-operator", repoURL: "https://percona.github.io/percona-helm-charts", version: "1.3.0"}
				release: {name: "mysql", namespace: "mysql-system"}
				options: includeCRDs: false
				values: {
					fullnameOverride:   "mysql-operator"
					replicaCount:       1
					watchAllNamespaces: false
					watchNamespace:     "mysql"
					rbac: create: false
					disableTelemetry: true
				} @exact()
			}
		}
		components: "mysql-system-namespace": properties: objects: [{kind: "Namespace", metadata: {name: "mysql-system", labels: "pod-security.kubernetes.io/enforce": "baseline"}}] @exact()
		components: "mysql-namespace": properties: objects: [{
			kind: "Namespace"
			metadata: {name: "mysql", labels: {
				"pod-security.kubernetes.io/enforce": "baseline"
				"pod-security.kubernetes.io/audit":   "restricted"
				"pod-security.kubernetes.io/warn":    "restricted"
			} @exact()}
		}] @exact()
		components: "mysql-policies": {
			dependsOn: ["mysql", "mysql-crds-access", =~"^mysql-crds-"] @exact()
			properties: objects: [for o in _protection {o}, {kind: "ValidatingAdmissionPolicy", metadata: name: "mysql-in-use"}, (_inUse & {ns: "mysql"}).out] @exact()
		}
		components: "mysql-in-use": {
			dependsOn: ["mysql-policies", "mysql", "mysql-crds-access", =~"^mysql-crds-"] @exact()
			properties: objects: [{kind: "ConfigMap", metadata: {name: "mysql-in-use", namespace: "mysql-system"}}] @exact()
		}
		components: "mysql-operator-pdb"?: _|_
		components: "crate-mysql": _crateDefs
		application: spec: {
			components: [
				{name: "mysql-system-namespace"},
				{name: "mysql-namespace"},
				{name: "mysql-rbac"},
				{name: "mysql"},
				{name: "mysql-crds-access"},
				(_crdsJob & {}).out,
				{name: "mysql-policies"},
				{name: "mysql-in-use"},
				{name: "mysql-migrations"},
				{name: "mysql-guard-access"},
				{name: =~"^guard-"},
				{name: "mysql-verify-access"},
				{name: =~"^verify-"},
				{name: "crate-mysql"},
			] @exact()
			policies: [
				{type: "topology", name: "deploy-mysql", properties: clusters: ["local"] @exact()},
				{type: "override", name: "mysql-deploy", properties: selector: ["mysql-system-namespace", "mysql-namespace", "mysql-rbac", "mysql", "mysql-crds-access", =~"^mysql-crds-", "mysql-policies", "mysql-in-use"] @exact()},
				{type: "garbage-collect", name: "mysql-keep", properties: {
					order: "dependency"
					rules: [{selector: {componentNames: ["mysql-namespace"], resourceTypes: ["Namespace"]}, strategy: "never"}] @exact()
				}},
				{type: "take-over", name: "mysql-namespace-take-over", properties: rules: [{selector: {componentNames: ["mysql-system-namespace", "mysql-namespace"], resourceTypes: ["Namespace"]}}] @exact()},
				{name: "mysql-crds-clean-up", type: "garbage-collect"},
			] @contains()
			workflow: steps: [
				{name: "install-owners", properties: crdNames: _crdNames @exact()},
				{name: "guard", type: "deploy"},
				{name: "guard-clean-up", type: "mysql-install-check"},
				{name: "deploy", type: "deploy", properties: policies: ["deploy-mysql", "mysql-deploy"] @exact()},
				{name: "verify", type: "deploy"},
				{name: "verify-clean-up", type: "mysql-install-check"},
				{name: "crate-mysql"},
			] @exact()
		}
		plan: scenarios: {flux: false, argo: false} @exact()
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & _a & {
	expect: components: "mysql-crds-access": properties: objects: [_, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"]}] @exact()
	}, _] @exact()
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & _a & {
	parameter: crdsURL: "https://mirror.example.com/percona/"
	expect: application: spec: components: [(_crdsJob & {url: "https://mirror.example.com/percona"}).out] @contains()
}

"a later 1.3 patch applies that release's CRDs": test.#AddonRender & _a & {
	parameter: version: "1.3.1"
	expect: {
		components: "mysql": properties: chart: version: "1.3.1"
		application: spec: components: [(_crdsJob & {v: "1.3.1"}).out] @contains()
	}
}

"refuses an operator older than 1.3.0, the first that makes users from the cluster's spec": test.#AddonRender & _a & {
	parameter: version: "1.2.0"
	expect: error:      =~"version 1\\.2\\.0 is older than 1\\.3\\.0"
}

"refuses an operator minor newer than the addon knows, naming the way out": test.#AddonRender & _a & {
	parameter: version: "1.4.0"
	expect: error:      =~"operator 1\\.4\\.0 is newer than this addon knows: it carries the access and images of operator 1\\.3 only"
}

"refuses a major other than 1": test.#AddonRender & _a & {
	parameter: version: "2.0.0"
	expect: error:      =~"version 2\\.0\\.0 is major 2: this addon has definitions for major 1"
}

"refuses a range, since the CRDs come from one release": test.#AddonRender & _a & {
	parameter: version: "~1.3.0"
	expect: error:      =~"the CRDs Job applies one release's CRDs"
}

"refuses a version that isn't one": test.#AddonRender & _a & {
	parameter: version: "latest"
	expect: error:      =~"\"latest\" is not a version"
}

// --- the operator's access ---

"the operator gets a Role in mysql, and reads its own namespace, writing there only its lease, ConfigMaps and events": test.#AddonRender & _a & {
	expect: components: "mysql-rbac": {
		dependsOn: ["mysql-system-namespace", "mysql-namespace"] @exact()
		properties: objects: [
			{
				kind: "Role"
				metadata: {name: "mysql-operator", namespace: "mysql-system"}
				let Read = ["get", "list", "watch"]
				rules: [
					{apiGroups: [""], resources: ["configmaps", "persistentvolumeclaims", "secrets", "serviceaccounts", "services"], verbs: Read @exact()},
					{apiGroups: [""], resources: ["pods"] @exact(), verbs: Read @exact()},
					{apiGroups: ["", "events.k8s.io"], resources: ["events"], verbs: Read @exact()},
					{apiGroups: ["apps"], resources: ["deployments", "statefulsets"], verbs: Read @exact()},
					{apiGroups: ["batch"], resources: ["jobs"], verbs: Read @exact()},
					{apiGroups: ["cert-manager.io", "certmanager.k8s.io"], resources: ["certificates", "issuers"], verbs: Read @exact()},
					{apiGroups: ["coordination.k8s.io"], resources: ["leases"], verbs: Read @exact()},
					{apiGroups: ["policy"], resources: ["poddisruptionbudgets"], verbs: Read @exact()},
					{apiGroups: ["ps.percona.com"], resources: ["perconaservermysqlbackups", "perconaservermysqlclustersets", "perconaservermysqlrestores", "perconaservermysqls"], verbs: Read @exact()},
					{apiGroups: ["rbac.authorization.k8s.io"], resources: ["rolebindings", "roles"], verbs: Read @exact()},
					{apiGroups: [""], resources: ["configmaps"], verbs: ["create", "delete", "get", "list", "patch", "update", "watch"]},
					{apiGroups: ["coordination.k8s.io"], resources: ["leases"], verbs: ["create", "delete", "get", "list", "patch", "update", "watch"]},
					{apiGroups: [""], resources: ["events"], verbs: ["create", "patch"]},
				] @exact()
			},
			(_binding & {ns: "mysql-system"}).out,
			{
				kind: "Role"
				metadata: {name: "mysql-operator", namespace: "mysql"}
				rules: [
					{apiGroups: [""], resources: ["secrets"] @contains(), verbs: ["create", "delete", "get", "list", "patch", "update", "watch"]},
					{apiGroups: [""], resources: ["pods", "pods/exec"], verbs: ["deletecollection"] @contains()},
					{apiGroups: ["", "events.k8s.io"]},
					{apiGroups: ["apps"]},
					{apiGroups: ["batch"], resources: ["jobs"]},
					{apiGroups: ["cert-manager.io", "certmanager.k8s.io"], resources: ["certificates", "issuers"]},
					{apiGroups: ["coordination.k8s.io"]},
					{apiGroups: ["policy"]},
					{apiGroups: ["ps.percona.com"], resources: ["perconaservermysqls/status", "perconaservermysqlrestores/status", "perconaservermysqlbackups/finalizers"] @contains()},
					{apiGroups: ["rbac.authorization.k8s.io"]},
				] @exact()
			},
			(_binding & {ns: "mysql"}).out,
		] @exact()
	}
}

"namespaces lists more, each with a Role, an in-use binding and the guard's read": test.#AddonRender & _a & {
	parameter: namespaces: ["mysql", "payments"]
	expect: {
		components: "mysql": properties: values: watchNamespace: "mysql,payments"
		components: "mysql-rbac": properties: objects: [{kind: "Role", metadata: namespace: "payments"}, (_binding & {ns: "payments"}).out] @contains()
		components: "mysql-policies": properties: objects: [(_inUse & {ns: "mysql"}).out, (_inUse & {ns: "payments"}).out] @contains()
		components: "mysql-guard-access": properties: objects: [{
			kind: "ClusterRole"
			rules: [
				{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]},
				{apiGroups: [""], resources: ["namespaces"], resourceNames: ["payments"] @exact(), verbs: ["get"]},
			] @exact()
		}] @contains()
		application: spec: components: [{name: =~"^guard-", properties: cmd: [_, _, _, _, _, _, #"{"namespace":"mysql-system","installWith":"vela","namespaces":["payments"],"release":"mysql"}"#]}] @contains()
	}
}

"namespaces without mysql makes no mysql namespace": test.#AddonRender & _a & {
	parameter: namespaces: ["payments"]
	expect: {
		components: "mysql-namespace"?: _|_
		components: "mysql-rbac": dependsOn: ["mysql-system-namespace"] @exact()
	}
}

"namespaces * works everywhere through the chart's ClusterRole, with no in-use guard a binding can't express": test.#AddonRender & _a & {
	parameter: namespaces: ["*"]
	expect: {
		components: "mysql": {
			dependsOn: [=~"^mysql-crds-", "mysql-system-namespace"] @exact()
			properties: values: {watchAllNamespaces: true, rbac: create: true, watchNamespace?: _|_}
		}
		components: "mysql-rbac"?: _|_
		components: "mysql-policies": properties: objects: _protection @exact()
		components: "mysql-namespace"?: _|_
	}
}

"refuses * beside other namespaces": test.#AddonRender & _a & {
	parameter: namespaces: ["*", "mysql"]
	expect: error: =~"namespaces lists .{1,8} beside other namespaces"
}

"refuses the operator's own namespace": test.#AddonRender & _a & {
	parameter: namespaces: ["mysql-system"]
	expect: error: =~"namespaces lists mysql-system, the operator's own namespace"
}

"refuses a namespace listed twice": test.#AddonRender & _a & {
	parameter: namespaces: ["mysql", "payments", "mysql"]
	expect: error: =~"namespaces lists mysql twice"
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

"replicas, resources, placement and pull secrets reach the operator": test.#AddonRender & _a & {
	parameter: {
		replicas: 2
		resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"}
		nodeSelector: "kubernetes.io/os": "linux"
		tolerations: [{key: "dedicated", value: "data", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		imagePullSecrets: ["mirror"]
	}
	expect: components: "mysql": properties: values: {
		replicaCount: 2
		resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"} @exact()
		nodeSelector: {"kubernetes.io/os": "linux"} @exact()
		tolerations: [{key: "dedicated", operator: "Equal", value: "data", effect: "NoSchedule"}] @exact()
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["system"]}]}]
		imagePullSecrets: [{name: "mirror"}] @exact()
	}
}

"refuses no replicas": test.#AddonRender & _a & {
	parameter: replicas: 0
	expect: error: _
}

"highAvailability keeps one operator through a drain": test.#AddonRender & _a & {
	parameter: {replicas: 2, highAvailability: true}
	expect: {
		components: "mysql-operator-pdb": {
			dependsOn: ["mysql-system-namespace"] @exact()
			properties: objects: [{
				kind: "PodDisruptionBudget"
				metadata: {name: "mysql-operator", namespace: "mysql-system"}
				spec: {minAvailable: 1, selector: matchLabels: {"app.kubernetes.io/name": "ps-operator"} @exact()}
			}] @exact()
		}
		application: spec: policies: [{name: "mysql-deploy", properties: selector: ["mysql-operator-pdb"] @contains()}] @contains()
	}
}

"refuses highAvailability with one replica": test.#AddonRender & _a & {
	parameter: highAvailability: true
	expect: error: =~"highAvailability keeps one operator up through node drains, so it needs replicas of 2 or more"
}

"telemetry is sent only when asked for": test.#AddonRender & _a & {
	parameter: telemetry: true
	expect: components: "mysql": properties: values: disableTelemetry: false
}

"imageRegistry prefixes the operator's image": test.#AddonRender & _a & {
	parameter: imageRegistry: "registry.example.com/"
	expect: components: "mysql": properties: values: image: {repository: "registry.example.com/percona/percona-server-mysql-operator"} @exact()
}

"values win over a parameter's mapping, and reach the chart where no parameter goes": test.#AddonRender & _a & {
	parameter: {replicas: 2, values: {replicaCount: 3, env: logLevel: "DEBUG"}}
	expect: components: "mysql": properties: values: {replicaCount: 3, env: logLevel: "DEBUG"}
}

// --- installers and clusters ---

"flux: a HelmRelease that skips the CRDs, after the access, needing fluxcd 4": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: {
		plan: scenarios: {flux: true, argo: false} @exact()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		components: "mysql": {
			dependsOn: [=~"^mysql-crds-", "mysql-rbac"] @exact()
			properties: objects: [_, {kind: "HelmRelease", spec: {targetNamespace: "mysql-system", install: crds: "Skip"}}]
		}
		application: spec: workflow: steps: [{name: "install-ready", properties: installWith: "flux"}, {name: "verify"}, {name: "verify-clean-up"}] @contains()
	}
}

"argo: an Argo CD Application that skips the CRDs, needing argocd 1": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: {
		plan: scenarios: {flux: false, argo: true} @exact()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		components: "mysql": {
			dependsOn: [=~"^mysql-crds-", "mysql-rbac"] @exact()
			properties: objects: [{kind: "Application", spec: source: helm: skipCrds: true}]
		}
	}
}

"chartInstall false ships the definitions and deletion protection alone": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: {
		components: "crate-mysql": _crateDefs
		components: "mysql-policies": {
			dependsOn?: _|_
			properties: objects: _protection @exact()
		}
		components: "mysql"?:                  _|_
		components: "mysql-rbac"?:             _|_
		components: "mysql-namespace"?:        _|_
		components: "mysql-system-namespace"?: _|_
		components: "mysql-in-use"?:           _|_
		application: spec: policies: [{name: "mysql-deploy"}] @contains() @not()
	}
}

"named clusters replace the hub": test.#AddonRender & _a & {
	parameter: clusters: ["spoke-1", "spoke-2"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-mysql", properties: clusters: ["spoke-1", "spoke-2"] @exact()}] @contains()
}

"the plan enables neither installer's addon on vela": test.#AddonRender & _a & {
	expect: plan: dependencies: [{name: "fluxcd"}] @contains() @not()
}
