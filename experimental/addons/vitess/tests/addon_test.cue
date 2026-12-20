import "vela/test"

_a: addon: ".."

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// vitess/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-vitess"
	spec: components: [{
		properties: {
			objects: [
				{kind: "ComponentDefinition", metadata: name: "vitess-v1alpha1-cluster", spec: {crate: "vitess", apiVersion: "v1alpha1"}},
				{kind: "TraitDefinition", metadata: name: "vitess-v1alpha1-keyspace", spec: {crate: "vitess", apiVersion: "v1alpha1"}},
				for n in ["schema", "vreplication", "backup"] {
					kind: "WorkflowStepDefinition"
					metadata: name: "vitess-v1alpha1-\(n)"
					spec: {crate: "vitess", apiVersion: "v1alpha1"}
				},
				{kind: "SourceDefinition", metadata: name: "vitess-v1alpha1-connection", spec: {crate: "vitess", apiVersion: "v1alpha1"}},
			] @contains()
		}
	}]
}]

// The binding of the operator's ClusterRole in one namespace.
#Binding: {
	ns: string
	out: {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: "vitess-operator", namespace: ns}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "vitess-operator"}
		subjects: [{kind: "ServiceAccount", name: "vitess-operator", namespace: "vitess-system"}] @exact()
	}
}

_watching: {
	ns: string
	out: [{kind: "Deployment", spec: template: spec: containers: [{env: [{name: "WATCH_NAMESPACE", value: ns}] @contains()}]}] @contains()
}

// --- the install ---

"installs vitess-operator 2.17.2 for Vitess 24 and 23: CRDs, namespaces, operator, policies, then the in-use marker": test.#AddonRender & _a & {
	expect: {
		components: "crate-vitess": _crateDefs
		application: spec: {
			components: [
				{name: "vitess-crds-access"},
				{name: =~"^vitess-crds-[0-9a-f]{10}$", type: "task", dependsOn: ["vitess-crds-access"]},
				{name: "vitess-system-namespace", type: "k8s-objects", properties: objects: [{kind: "Namespace", metadata: {name: "vitess-system", labels: {"pod-security.kubernetes.io/enforce": "restricted", "pod-security.kubernetes.io/audit": "restricted", "pod-security.kubernetes.io/warn": "restricted"} @exact()}}] @exact()},
				{name: "vitess-namespace", type: "k8s-objects", properties: objects: [{kind: "Namespace", metadata: {name: "vitess", labels: "pod-security.kubernetes.io/enforce": "baseline"}}] @exact()},
				{name: "vitess-operator", type: "k8s-objects", dependsOn: [=~"^vitess-crds-", "vitess-system-namespace", "vitess-namespace"] @exact(), properties: kstatus: enabled: true},
				{name: "vitess-policies", type: "k8s-objects", dependsOn: [=~"^vitess-crds-"] @exact()},
				{name: "vitess-in-use-guard", dependsOn: ["vitess-operator", "vitess-policies"] @exact()},
				{name: "vitess-in-use", dependsOn: ["vitess-in-use-guard", "vitess-operator", "vitess-policies"] @exact()},
				{name: "vitess-migrations"},
				{name: "vitess-guard-access"},
				{name: =~"^guard-"},
				{name: "vitess-verify-access"},
				{name: =~"^verify-"},
				{name: "crate-vitess"},
			] @exact()
			policies: [
				{type: "topology", name: "deploy-vitess", properties: clusters: ["local"] @exact()},
				{type: "override", name: "vitess-components"},
				{type: "garbage-collect", name: "vitess-gc", properties: {
					order: "dependency"
					rules: [{selector: {componentNames: ["vitess-namespace"], resourceTypes: ["Namespace"]}, strategy: "never"}] @exact()
				}},
				{type: "take-over", name: "vitess-take-over", properties: rules: [{selector: {componentNames: ["vitess-namespace"], resourceTypes: ["Namespace"]}}] @exact()},
				{type: "garbage-collect", name: "vitess-crds-clean-up"},
				{type: "override", name: "vitess-guard"},
				{type: "override", name: "vitess-verify"},
				{type: "apply-once", name: "vitess-guard-once"},
			] @exact()
			workflow: steps: [
				{name: "guard", type: "deploy"},
				{name: "guard-clean-up", type: "vitess-install-check"},
				{name: "deploy", type: "deploy", properties: policies: ["deploy-vitess", "vitess-components"] @exact()},
				{name: "verify", type: "deploy"},
				{name: "verify-clean-up", type: "vitess-install-check"},
				{name: "crate-vitess"},
			] @exact()
		}
	}
}

"applies upstream's eight CRDs from the release, from a Job": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^vitess-crds-"
		type: "task"
		properties: env: [{name: "HOME"}, {name: "CRDS", value: =~"^https://raw.githubusercontent.com/planetscale/vitess-operator/v2.17.2/deploy/crds/planetscale.com_etcdlockservers.yaml .*planetscale.com_vitessshards.yaml$"}, {name: "FIELD_MANAGER", value: "vitess-addon"}] @exact()
	}] @contains()
}

"runs the operator hardened, watching its own namespace and vitess, bound in both": test.#AddonRender & _a & {
	expect: components: "vitess-operator": properties: objects: [
		{kind: "ServiceAccount", metadata: {name: "vitess-operator", namespace: "vitess-system"}},
		{kind: "ClusterRole", metadata: name: "vitess-operator"},
		(#Binding & {ns: "vitess-system"}).out,
		(#Binding & {ns: "vitess"}).out,
		{kind: "PriorityClass", metadata: name: "vitess-operator-control-plane"},
		{kind: "PriorityClass", metadata: name: "vitess"},
		{
			kind: "Deployment"
			metadata: {name: "vitess-operator", namespace: "vitess-system"}
			spec: {
				replicas: 1
				template: spec: {
					serviceAccountName: "vitess-operator"
					priorityClassName:  "vitess-operator-control-plane"
					// vitess's group, for the backup subcontroller forked from this pod to read a backup volume's files.
					securityContext: {runAsNonRoot: true, runAsUser: 65532, runAsGroup: 65532, supplementalGroups: [999] @exact(), seccompProfile: type: "RuntimeDefault"} @exact()
					volumes: [{name: "tmp", emptyDir: {}}] @exact()
					containers: [{
						image: "planetscale/vitess-operator:v2.17.2"
						// Its own namespace too: the backup storage controller reads its own Pod there.
						env: [{name: "WATCH_NAMESPACE", value: "vitess-system,vitess"}] @contains()
						ports: [{name: "metrics", containerPort: 8383}] @exact()
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]} @exact()
						volumeMounts: [{name: "tmp", mountPath: "/tmp"}] @exact()
					}] @exact()
					nodeSelector?: _|_
				}
			}
		},
	] @exact()
}

"never binds the operator cluster-wide unless namespaces is [\"*\"]": test.#AddonRender & _a & {
	expect: components: "vitess-operator": properties: objects: [{kind: "ClusterRoleBinding"}] @contains() @not()
}

"watches the namespaces listed, the user's own, and its own, binding the operator in each and making none of them": test.#AddonRender & _a & {
	parameter: namespaces: ["payments", "orders"]
	expect: {
		components: "vitess-namespace"?: _|_
		components: "vitess-operator": {
			dependsOn: [=~"^vitess-crds-", "vitess-system-namespace"] @exact()
			properties: objects: [(#Binding & {ns: "vitess-system"}).out, (#Binding & {ns: "payments"}).out, (#Binding & {ns: "orders"}).out, (_watching & {ns: "vitess-system,payments,orders"}).out[0]] @contains()
		}
		application: spec: policies: [{name: "vitess-take-over"}] @contains() @not()
	}
}

"watches every namespace with [\"*\"], bound cluster-wide, with no in-use guard to read them": test.#AddonRender & _a & {
	parameter: namespaces: ["*"]
	expect: {
		components: "vitess-in-use-guard"?: _|_
		components: "vitess-in-use": dependsOn: ["vitess-operator", "vitess-policies"] @exact()
		components: "vitess-operator": properties: objects: [
			{kind: "ClusterRoleBinding", metadata: {name: "vitess-operator", namespace?: _|_}, subjects: [{namespace: "vitess-system"}]},
			(_watching & {ns: ""}).out[0],
		] @contains()
	}
}

"[\"*\"] binds the operator in no namespace of its own but vitess-system": test.#AddonRender & _a & {
	parameter: namespaces: ["*"]
	expect: components: "vitess-operator": properties: objects: [{kind: "RoleBinding", metadata: namespace: "vitess"}] @contains() @not()
}

"refuses \"*\" beside other namespaces": test.#AddonRender & _a & {
	parameter: namespaces: ["*", "orders"]
	expect: error: =~"beside other namespaces: .* already means every namespace, so list it alone"
}

"refuses the operator's own namespace": test.#AddonRender & _a & {
	parameter: namespaces: ["vitess-system"]
	expect: error: =~"namespaces lists vitess-system, the operator's own namespace"
}

"refuses a namespace listed twice": test.#AddonRender & _a & {
	parameter: namespaces: ["orders", "orders"]
	expect: error: =~"namespaces lists orders twice"
}

"refuses no namespaces": test.#AddonRender & _a & {
	parameter: namespaces: []
	expect: error: _
}

"version 2.16.0 runs Vitess 23 and 22, from its own manifests and CRDs": test.#AddonRender & _a & {
	parameter: version: "2.16.0"
	expect: {
		components: "vitess-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{image: "planetscale/vitess-operator:v2.16.0"}]}] @contains()
		components: "vitess-policies": properties: objects: [{
			kind: "ValidatingAdmissionPolicy"
			metadata: name: "vitess-version-skew"
			spec: validations: [{expression: "variables.majors.all(m, m == 23 || m == 22)"}, _, _, _] @exact()
		}] @contains()
		application: spec: components: [{name: =~"^vitess-crds-", properties: env: [_, {value: =~"/v2.16.0/deploy/crds/"}, _]}] @contains()
	}
}

"refuses an operator version the addon doesn't carry": test.#AddonRender & _a & {
	parameter: version: "2.15.0"
	expect: error: _
}

"operator settings reach its Deployment": test.#AddonRender & _a & {
	parameter: {
		replicas: 2
		resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "256Mi"}
		nodeSelector: "kubernetes.io/arch": "amd64"
		tolerations: [{key: "dedicated", operator: "Equal", value: "db", effect: "NoSchedule"}]
		priorityClassName: "platform"
		imageRegistry:     "registry.example.com/"
		imagePullSecrets: ["mirror"]
	}
	expect: components: "vitess-operator": properties: objects: [{kind: "Deployment", spec: {
		replicas: 2
		template: spec: {
			nodeSelector: {"kubernetes.io/arch": "amd64"} @exact()
			tolerations: [{key: "dedicated"}]
			priorityClassName: "platform"
			imagePullSecrets: [{name: "mirror"}] @exact()
			containers: [{image: "registry.example.com/planetscale/vitess-operator:v2.17.2", resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "256Mi"} @exact()}]
		}
	}}] @contains()
}

"monitoring adds a PodMonitor on the operator's metrics": test.#AddonRender & _a & {
	parameter: monitoring: true
	expect: components: "vitess-operator": properties: objects: [{kind: "PodMonitor", metadata: {name: "vitess-operator", namespace: "vitess-system"}, spec: podMetricsEndpoints: [{port: "metrics"}] @exact()}] @contains()
}

"clusters places Vitess on the named clusters": test.#AddonRender & _a & {
	parameter: clusters: ["db-eu"]
	expect: application: spec: policies: [{type: "topology", properties: clusters: ["db-eu"] @exact()}] @contains()
}

"crdsURL names a mirror for the CRDs": test.#AddonRender & _a & {
	parameter: crdsURL: "https://mirror.example.com/vitess-operator/"
	expect: application: spec: components: [{name: =~"^vitess-crds-", properties: env: [_, {value: =~"^https://mirror.example.com/vitess-operator/v2.17.2/deploy/crds/planetscale.com_etcdlockservers.yaml"}, _]}] @contains()
}

"installOperator=false installs deletion protection and the definitions, with no operator, check or workflow": test.#AddonRender & _a & {
	parameter: installOperator: false
	expect: {
		components: "crate-vitess": _crateDefs
		components: "vitess-operator"?:     _|_
		components: "vitess-migrations"?:   _|_
		components: "vitess-guard-access"?: _|_
		components: "vitess-policies": properties: objects: [{kind: "ValidatingAdmissionPolicy", metadata: name: "vitess-deletion-protection"}, {kind: "ValidatingAdmissionPolicyBinding", metadata: name: "vitess-deletion-protection"}] @exact()
		application: spec: {
			components: [{name: "vitess-policies"}, {name: "crate-vitess"}] @exact()
			policies: [{name: "vitess-components" | "vitess-gc" | "vitess-take-over" | =~"-crds-clean-up$" | "vitess-guard" | "vitess-verify"}] @contains() @not()
			workflow: steps: [{name: "deploy" | "guard" | "verify"}] @contains() @not()
		}
	}
}

// --- the policies ---

"refuses each change that would lose data, cluster-wide and failing closed": test.#AddonRender & _a & {
	expect: components: "vitess-policies": properties: objects: [
		{kind: "ValidatingAdmissionPolicy", metadata: name: "vitess-deletion-protection", spec: {failurePolicy: "Fail", matchConstraints: resourceRules: [{apiGroups: ["planetscale.com"], resources: ["vitessclusters"], operations: ["DELETE"]}] @exact()}},
		{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "vitess-deletion-protection", spec: {policyName: "vitess-deletion-protection", validationActions: ["Deny"]} @exact()},
		{kind: "ValidatingAdmissionPolicy", metadata: name: "vitess-partition-safety", spec: matchConstraints: resourceRules: [{operations: ["UPDATE"]}]},
		{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "vitess-partition-safety"},
		{kind: "ValidatingAdmissionPolicy", metadata: name: "vitess-version-skew", spec: {
			matchConstraints: resourceRules: [{operations: ["CREATE", "UPDATE"]}]
			validations: [{expression: "variables.majors.all(m, m == 24 || m == 23)"}, _, _, _] @exact()
		}},
		{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "vitess-version-skew"},
	] @exact()
}

"the in-use guard refuses deleting its marker while a cluster or lockserver exists in a watched namespace": test.#AddonRender & _a & {
	parameter: namespaces: ["payments", "orders"]
	expect: {
		components: "vitess-in-use-guard": properties: objects: [
			{kind: "ValidatingAdmissionPolicy", metadata: name: "vitess-in-use-vitessclusters", spec: {paramKind: {apiVersion: "planetscale.com/v2", kind: "VitessCluster"}, matchConstraints: resourceRules: [{resources: ["configmaps"], operations: ["DELETE"], resourceNames: ["vitess-in-use"]}]}},
			{kind: "ValidatingAdmissionPolicy", metadata: name: "vitess-in-use-etcdlockservers", spec: paramKind: kind: "EtcdLockserver"},
			{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "vitess-in-use-vitessclusters-payments", spec: {policyName: "vitess-in-use-vitessclusters", paramRef: {namespace: "payments", selector: {}, parameterNotFoundAction: "Allow"} @exact(), matchResources: namespaceSelector: matchLabels: {"kubernetes.io/metadata.name": "vitess-system"} @exact()}},
			{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "vitess-in-use-vitessclusters-orders"},
			{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "vitess-in-use-etcdlockservers-payments"},
			{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "vitess-in-use-etcdlockservers-orders"},
		] @exact()
		components: "vitess-in-use": properties: objects: [{kind: "ConfigMap", metadata: {name: "vitess-in-use", namespace: "vitess-system"}}] @exact()
	}
}

// vela def test applies no upgrades: rules (kubevela#7969): the refused downgrade is proved on k3d.

"an upgrade from 2.16.0 to 2.17.2 moves the operator and its CRDs, checking again before and after": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: version: "2.16.0"
	parameter: version:          "2.17.2"
	expect: {
		components: "vitess-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{image: "planetscale/vitess-operator:v2.17.2"}]}] @contains()
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}, {name: "crate-vitess"}] @exact()
	}
}
