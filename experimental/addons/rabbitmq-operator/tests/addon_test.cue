import "vela/test"

_a: addon: ".."

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// rabbitmq-operator/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-rabbitmq-operator"
	spec: components: [{
		properties: {
			objects: [
				for n in ["cluster", "vhost", "queue", "exchange", "policy", "user", "shovel"] {
					kind: "ComponentDefinition"
					metadata: name: "rabbitmq-operator-v1alpha1-\(n)"
					spec: {crate: "rabbitmq-operator", apiVersion: "v1alpha1"}
				},
				{kind: "TraitDefinition", metadata: name: "rabbitmq-operator-v1alpha1-binding", spec: {crate: "rabbitmq-operator", apiVersion: "v1alpha1"}},
				{kind: "SourceDefinition", metadata: name: "rabbitmq-operator-v1alpha1-connection", spec: {crate: "rabbitmq-operator", apiVersion: "v1alpha1"}},
			] @contains()
		}
	}]
}]

// An operator's manager role bound in one namespace.
#Binding: {
	ns:      string
	name:    string
	role:    string
	account: string
	out: {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {"name": name, namespace: ns} @exact()
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: role} @exact()
		subjects: [{kind: "ServiceAccount", name: account, namespace: "rabbitmq-system"}] @exact()
	}
}
#COBinding: (#Binding & {name: "rabbitmq-cluster-operator-rolebinding", role: "rabbitmq-cluster-operator-role", account: "rabbitmq-cluster-operator"})
#MTOBinding: (#Binding & {name: "messaging-topology-manager-rolebinding", role: "messaging-topology-manager-role", account: "messaging-topology-operator"})

_scoped: {
	ns: string
	out: [{kind: "Deployment", spec: template: spec: containers: [{env: [{name: "OPERATOR_SCOPE_NAMESPACE", value: ns}] @contains()}]}] @contains()
}

// --- the install ---

"installs both operators 2.23.3 and 1.20.6: CRDs, namespaces, operators, policies, then the in-use marker": test.#AddonRender & _a & {
	expect: {
		components: "crate-rabbitmq-operator": _crateDefs
		application: spec: {
			components: [
				{name: "rabbitmq-crds-access"},
				{name: =~"^rabbitmq-crds-[0-9a-f]{10}$", type: "task", dependsOn: ["rabbitmq-crds-access"]},
				{name: "rabbitmq-system-namespace", type: "k8s-objects", properties: objects: [{kind: "Namespace", metadata: {name: "rabbitmq-system", labels: {"pod-security.kubernetes.io/enforce": "restricted", "pod-security.kubernetes.io/audit": "restricted", "pod-security.kubernetes.io/warn": "restricted"} @exact()}}] @exact()},
				{name: "rabbitmq-namespace", type: "k8s-objects", properties: objects: [{kind: "Namespace", metadata: {name: "rabbitmq", labels: "pod-security.kubernetes.io/enforce": "baseline"}}] @exact()},
				{name: "cluster-operator", type: "k8s-objects", dependsOn: [=~"^rabbitmq-crds-", "rabbitmq-system-namespace", "rabbitmq-namespace"] @exact(), properties: kstatus: enabled: true},
				{name: "topology-operator", type: "k8s-objects", dependsOn: [=~"^rabbitmq-crds-", "rabbitmq-system-namespace", "rabbitmq-namespace"] @exact(), properties: kstatus: enabled: true},
				{name: "rabbitmq-policies", type: "k8s-objects", dependsOn: [=~"^rabbitmq-crds-"] @exact()},
				{name: "rabbitmq-in-use-guard", dependsOn: ["cluster-operator", "topology-operator", "rabbitmq-policies"] @exact()},
				{name: "rabbitmq-in-use", dependsOn: ["rabbitmq-in-use-guard", "cluster-operator", "topology-operator", "rabbitmq-policies"] @exact()},
				{name: "rabbitmq-operator-migrations"},
				{name: "rabbitmq-operator-guard-access"},
				{name: =~"^guard-"},
				{name: "rabbitmq-operator-verify-access"},
				{name: =~"^verify-"},
				{name: "crate-rabbitmq-operator"},
			] @exact()
			policies: [
				{type: "topology", name: "deploy-rabbitmq-operator", properties: clusters: ["local"] @exact()},
				{type: "override", name: "rabbitmq-components"},
				{type: "garbage-collect", name: "rabbitmq-gc", properties: {
					order: "dependency"
					rules: [{selector: {componentNames: ["rabbitmq-namespace", "ns-rabbitmq-operator"], resourceTypes: ["Namespace"]}, strategy: "never"}] @exact()
				}},
				{type: "take-over", name: "rabbitmq-take-over", properties: rules: [{selector: {componentNames: ["rabbitmq-namespace"], resourceTypes: ["Namespace"]}}] @exact()},
				{type: "garbage-collect", name: "rabbitmq-crds-clean-up"},
				{type: "override", name: "rabbitmq-operator-guard"},
				{type: "override", name: "rabbitmq-operator-verify"},
				{type: "apply-once", name: "rabbitmq-operator-guard-once"},
			] @exact()
			workflow: steps: [
				{name: "guard", type: "deploy"},
				{name: "guard-clean-up", type: "rabbitmq-operator-install-check"},
				{name: "deploy", type: "deploy", properties: policies: ["deploy-rabbitmq-operator", "rabbitmq-components"] @exact()},
				{name: "verify", type: "deploy"},
				{name: "verify-clean-up", type: "rabbitmq-operator-install-check"},
				{name: "crate-rabbitmq-operator"},
			] @exact()
		}
	}
}

"the CRDs Job applies only the CRDs of both release manifests at the pair, counting all 14": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^rabbitmq-crds-"
		properties: {
			cmd: ["sh", "-c", =~#"yq 'select\(.kind == "CustomResourceDefinition"\)' /tmp/cluster-operator.yaml"#]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "FIELD_MANAGER", value: "rabbitmq-addon"},
				{name: "CLUSTER_OPERATOR", value: "https://github.com/rabbitmq/cluster-operator/releases/download/v2.23.3/cluster-operator.yml"},
				{name: "TOPOLOGY_OPERATOR", value: "https://github.com/rabbitmq/messaging-topology-operator/releases/download/v1.20.6/messaging-topology-operator-with-certmanager.yaml"},
				{name: "CRD_COUNT", value: "14"},
			] @exact()
		}
	}] @contains()
}

"crdsURL points the CRDs Job at a mirror of both releases": test.#AddonRender & _a & {
	parameter: crdsURL: "https://mirror.example.com/rabbitmq/"
	expect: application: spec: components: [{
		name: =~"^rabbitmq-crds-"
		properties: env: [_, _, {value: "https://mirror.example.com/rabbitmq/cluster-operator/releases/download/v2.23.3/cluster-operator.yml"}, {value: "https://mirror.example.com/rabbitmq/messaging-topology-operator/releases/download/v1.20.6/messaging-topology-operator-with-certmanager.yaml"}, _] @exact()
	}] @contains()
}

"cluster-operator runs from ghcr.io at 2.23.3, scoped to rabbitmq, its manager role bound there and nowhere else": test.#AddonRender & _a & {
	expect: components: "cluster-operator": properties: objects: [
		{kind: "ServiceAccount", metadata: {name: "rabbitmq-cluster-operator", namespace: "rabbitmq-system"}},
		{kind: "Role", metadata: {name: "rabbitmq-cluster-leader-election-role", namespace: "rabbitmq-system"}},
		{kind: "RoleBinding", metadata: {name: "rabbitmq-cluster-leader-election-rolebinding", namespace: "rabbitmq-system"}},
		{kind: "Service", metadata: {name: "cluster-operator-webhook-service", namespace: "rabbitmq-system"}},
		{kind: "Service", metadata: {name: "rabbitmq-cluster-operator-metrics-service", namespace: "rabbitmq-system"}},
		{kind: "Certificate", metadata: {name: "cluster-operator-serving-cert", namespace: "rabbitmq-system"}, spec: issuerRef: {kind: "Issuer", name: "selfsigned-issuer"}},
		{kind: "Issuer", metadata: {name: "selfsigned-issuer", namespace: "rabbitmq-system"}, spec: selfSigned: {}},
		{kind: "MutatingWebhookConfiguration", metadata: {name: "cluster-operator-mutating-webhook-configuration", namespace?: _|_}, webhooks: [{failurePolicy: "Fail"}]},
		{kind: "ValidatingWebhookConfiguration", metadata: {name: "cluster-operator-validating-webhook-configuration", namespace?: _|_}, webhooks: [{failurePolicy: "Fail"}]},
		{kind: "ClusterRole", metadata: {name: "rabbitmq-cluster-operator-role", namespace?: _|_}},
		(#COBinding & {ns: "rabbitmq"}).out,
		{
			kind: "Deployment"
			metadata: {name: "rabbitmq-cluster-operator", namespace: "rabbitmq-system"}
			spec: {
				replicas: 1
				template: spec: {
					serviceAccountName: "rabbitmq-cluster-operator"
					securityContext: {runAsNonRoot: true, seccompProfile: type: "RuntimeDefault"}
					volumes: [{name: "cluster-operator-webhook-certs"}, {name: "tmp", emptyDir: {}}] @exact()
					containers: [{
						image: "ghcr.io/rabbitmq/cluster-operator:2.23.3"
						env: [{name: "OPERATOR_NAMESPACE"}, {name: "OPERATOR_SCOPE_NAMESPACE", value: "rabbitmq"}] @exact()
						resources: {limits: {cpu: "200m", memory: "500Mi"}, requests: {cpu: "200m", memory: "500Mi"}} @exact()
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, runAsNonRoot: true, capabilities: drop: ["ALL"]}
						volumeMounts: [{mountPath: "/tmp/k8s-webhook-server/serving-certs"}, {name: "tmp", mountPath: "/tmp"}] @exact()
					}]
				}
			}
		},
	] @exact()
}

"leaves out the service-binding role, which nothing binds": test.#AddonRender & _a & {
	expect: components: "cluster-operator": properties: objects: [{kind: "ClusterRole", metadata: name: "rabbitmq-cluster-service-binding-role"}] @contains() @not()
}

"leaves out metrics-certs, which no pod mounts": test.#AddonRender & _a & {
	expect: components: "cluster-operator": properties: objects: [{kind: "Certificate", metadata: name: "metrics-certs"}] @contains() @not()
}

"cluster-operator has no ClusterRoleBinding: its role is bound per namespace": test.#AddonRender & _a & {
	expect: components: "cluster-operator": properties: objects: [{kind: "ClusterRoleBinding"}] @contains() @not()
}

"the topology manager role has no ClusterRoleBinding: it is bound per namespace": test.#AddonRender & _a & {
	expect: components: "topology-operator": properties: objects: [{kind: "ClusterRoleBinding", metadata: name: "messaging-topology-manager-rolebinding"}] @contains() @not()
}

"the operators bring no Namespace of their own": test.#AddonRender & _a & {
	expect: components: "topology-operator": properties: objects: [{kind: "Namespace"}] @contains() @not()
}

"the CRDs come from the Job, not the operator components": test.#AddonRender & _a & {
	expect: components: "topology-operator": properties: objects: [{kind: "CustomResourceDefinition"}] @contains() @not()
}

"the topology operator runs at 1.20.6, scoped to rabbitmq, leader-elected, with its metrics auth kept cluster-wide": test.#AddonRender & _a & {
	expect: components: "topology-operator": properties: objects: [
		{kind: "ClusterRoleBinding", metadata: name: "messaging-topology-metrics-auth-rolebinding", roleRef: name: "messaging-topology-metrics-auth-role"},
		{kind: "ClusterRole", metadata: name: "messaging-topology-manager-role"},
		(#MTOBinding & {ns: "rabbitmq"}).out,
		{
			kind: "Deployment"
			metadata: {name: "messaging-topology-operator", namespace: "rabbitmq-system"}
			spec: template: spec: {
				volumes: [{name: "cert"}, {name: "metrics-certs"}] @exact()
				containers: [{
					image: "ghcr.io/rabbitmq/messaging-topology-operator:1.20.6"
					args: [_, "--leader-elect", _, _, _] @exact()
					env: [{name: "OPERATOR_SCOPE_NAMESPACE", value: "rabbitmq"}] @exact()
					securityContext: readOnlyRootFilesystem: true
				}]
			}
		},
	] @contains()
}

"namespaces binds cluster-operator's role in each, and scopes it to them": test.#AddonRender & _a & {
	parameter: namespaces: ["orders", "rabbitmq", "billing"]
	expect: components: "cluster-operator": properties: objects: [(#COBinding & {ns: "orders"}).out, (#COBinding & {ns: "rabbitmq"}).out, (#COBinding & {ns: "billing"}).out, for o in (_scoped & {ns: "orders,rabbitmq,billing"}).out {o}] @contains()
}

"namespaces binds the topology operator's role in each, and scopes it to them": test.#AddonRender & _a & {
	parameter: namespaces: ["orders", "rabbitmq", "billing"]
	expect: components: "topology-operator": properties: objects: [(#MTOBinding & {ns: "orders"}).out, (#MTOBinding & {ns: "rabbitmq"}).out, (#MTOBinding & {ns: "billing"}).out, for o in (_scoped & {ns: "orders,rabbitmq,billing"}).out {o}] @contains()
}

"namespaces: the in-use guard reads each one": test.#AddonRender & _a & {
	parameter: namespaces: ["orders", "rabbitmq", "billing"]
	expect: components: "rabbitmq-in-use-guard": properties: objects: [
		{kind: "ValidatingAdmissionPolicy"},
		for n in ["orders", "rabbitmq", "billing"] {kind: "ValidatingAdmissionPolicyBinding", metadata: name: "rabbitmq-in-use-rabbitmqclusters-\(n)", spec: paramRef: namespace: n},
	] @exact()
}

"namespaces without rabbitmq makes no rabbitmq namespace": test.#AddonRender & _a & {
	parameter: namespaces: ["orders"]
	expect: application: spec: components: [{name: "rabbitmq-namespace"}] @contains() @not()
}

"namespaces without rabbitmq: the operators wait on the CRDs and their own namespace only": test.#AddonRender & _a & {
	parameter: namespaces: ["orders"]
	expect: application: spec: components: [{name: "cluster-operator", dependsOn: [=~"^rabbitmq-crds-", "rabbitmq-system-namespace"] @exact()}] @contains()
}

"namespaces without rabbitmq: the guard checks each namespace listed exists": test.#AddonRender & _a & {
	parameter: namespaces: ["orders"]
	expect: application: spec: components: [{name: =~"^guard-", properties: cmd: ["/migrate", "-addon", "rabbitmq-operator", "-phase", "guard", "-context", #"{"namespace":"rabbitmq-system","installWith":"vela","namespaces":["orders"],"watched":["orders"],"everywhere":false}"#] @exact()}] @contains()
}

"namespaces without rabbitmq takes nothing over": test.#AddonRender & _a & {
	parameter: namespaces: ["orders"]
	expect: application: spec: policies: [{type: "take-over"}] @contains() @not()
}

"namespaces [\"*\"] binds cluster-operator's role cluster-wide and watches everything": test.#AddonRender & _a & {
	parameter: namespaces: ["*"]
	expect: components: "cluster-operator": properties: objects: [
		{kind: "ClusterRoleBinding", metadata: name: "rabbitmq-cluster-operator-rolebinding", roleRef: name: "rabbitmq-cluster-operator-role", subjects: [{name: "rabbitmq-cluster-operator", namespace: "rabbitmq-system"}]},
		{kind: "Deployment", spec: template: spec: containers: [{env: [{name: "OPERATOR_NAMESPACE"}] @exact()}]},
	] @contains()
}

"namespaces [\"*\"] binds cluster-operator's role in no namespace": test.#AddonRender & _a & {
	parameter: namespaces: ["*"]
	expect: components: "cluster-operator": properties: objects: [{kind: "RoleBinding", metadata: name: "rabbitmq-cluster-operator-rolebinding"}] @contains() @not()
}

"namespaces [\"*\"] binds the topology operator's role cluster-wide and watches everything": test.#AddonRender & _a & {
	parameter: namespaces: ["*"]
	expect: components: "topology-operator": properties: objects: [
		{kind: "ClusterRoleBinding", metadata: name: "messaging-topology-manager-rolebinding"},
		{kind: "Deployment", spec: template: spec: containers: [{env: [] @exact()}]},
	] @contains()
}

"namespaces [\"*\"] has no in-use guard, and the marker waits on the operators alone": test.#AddonRender & _a & {
	parameter: namespaces: ["*"]
	expect: application: spec: components: [
		{name: =~"^rabbitmq-crds-"},
		{name: "rabbitmq-system-namespace"},
		{name: "cluster-operator"},
		{name: "topology-operator"},
		{name: "rabbitmq-policies"},
		{name: "rabbitmq-in-use", dependsOn: ["cluster-operator", "topology-operator", "rabbitmq-policies"] @exact()},
	] @contains()
}

"namespaces [\"*\"] makes no in-use guard": test.#AddonRender & _a & {
	parameter: namespaces: ["*"]
	expect: application: spec: components: [{name: "rabbitmq-in-use-guard"}] @contains() @not()
}

"refuses \"*\" beside other namespaces": test.#AddonRender & _a & {
	parameter: namespaces: ["*", "orders"]
	expect: error: =~"beside other namespaces: .* already means every namespace"
}

"refuses the operators' own namespace": test.#AddonRender & _a & {
	parameter: namespaces: ["rabbitmq-system"]
	expect: error: =~"namespaces lists rabbitmq-system, the operators' own namespace"
}

"refuses a namespace listed twice": test.#AddonRender & _a & {
	parameter: namespaces: ["orders", "orders"]
	expect: error: =~"namespaces lists orders twice"
}

"refuses an empty namespaces": test.#AddonRender & _a & {
	parameter: namespaces: []
	expect: error: =~"namespaces"
}

"replicas, resources and Pods placement reach both operators": test.#AddonRender & _a & {
	parameter: {
		replicas: 2
		resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "1Gi"}
		nodeSelector: role: "infra"
		tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}]
		affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 50, podAffinityTerm: {topologyKey: "kubernetes.io/hostname"}}]
		priorityClassName: "platform"
		imagePullSecrets: ["pull"]
	}
	_pod: {
		replicas: 2
		template: spec: {
			nodeSelector: {role: "infra"} @exact()
			tolerations: [{key: "infra", operator: "Exists", effect: "NoSchedule"}] @exact()
			affinity: podAntiAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 50}]
			priorityClassName: "platform"
			imagePullSecrets: [{name: "pull"}] @exact()
			containers: [{resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "1Gi"} @exact()}]
		}
	}
	expect: {
		components: "cluster-operator": properties: objects: [{kind: "Deployment", spec: _pod}] @contains()
		components: "topology-operator": properties: objects: [{kind: "Deployment", spec: _pod}] @contains()
	}
}

"with no placement set, the operators carry none": test.#AddonRender & _a & {
	expect: components: "cluster-operator": properties: objects: [{kind: "Deployment", spec: template: spec: {nodeSelector?: _|_, tolerations?: _|_, affinity?: _|_, priorityClassName?: _|_, imagePullSecrets?: _|_}}] @contains()
}

"imageRegistry swaps ghcr.io for a mirror on both operators": test.#AddonRender & _a & {
	parameter: imageRegistry: "registry.example.com/mirror/"
	expect: {
		components: "cluster-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{image: "registry.example.com/mirror/rabbitmq/cluster-operator:2.23.3"}]}] @contains()
		components: "topology-operator": properties: objects: [{kind: "Deployment", spec: template: spec: containers: [{image: "registry.example.com/mirror/rabbitmq/messaging-topology-operator:1.20.6"}]}] @contains()
	}
}

"monitoring adds a PodMonitor for cluster-operator": test.#AddonRender & _a & {
	parameter: monitoring: true
	expect: components: "cluster-operator": properties: objects: [{
		kind: "PodMonitor"
		metadata: {name: "rabbitmq-cluster-operator", namespace: "rabbitmq-system"}
		spec: {selector: matchLabels: "app.kubernetes.io/name": "rabbitmq-cluster-operator", podMetricsEndpoints: [{port: "metrics"}]}
	}] @contains()
}

"no PodMonitor without monitoring": test.#AddonRender & _a & {
	expect: components: "cluster-operator": properties: objects: [{kind: "PodMonitor"}] @contains() @not()
}

"clusters places the operators where it says": test.#AddonRender & _a & {
	parameter: clusters: ["local", "spoke-1"]
	expect: application: spec: policies: [{type: "topology", properties: clusters: ["local", "spoke-1"] @exact()}] @contains()
}

"the policies component holds the three admission policies and their bindings": test.#AddonRender & _a & {
	expect: components: "rabbitmq-policies": properties: objects: [
		{kind: "ValidatingAdmissionPolicy", metadata: name: "rabbitmq-deletion-protection", spec: {failurePolicy: "Fail", matchConstraints: resourceRules: [{resources: ["rabbitmqclusters"], operations: ["DELETE"]}]}},
		{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "rabbitmq-deletion-protection", spec: validationActions: ["Deny"]},
		{kind: "ValidatingAdmissionPolicy", metadata: name: "rabbitmq-scale-safety", spec: matchConstraints: resourceRules: [{operations: ["UPDATE"]}]},
		{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "rabbitmq-scale-safety"},
		{kind: "ValidatingAdmissionPolicy", metadata: name: "rabbitmq-version-skew", spec: matchConstraints: resourceRules: [{operations: ["UPDATE"]}]},
		{kind: "ValidatingAdmissionPolicyBinding", metadata: name: "rabbitmq-version-skew"},
	] @exact()
}

"the in-use marker sits in rabbitmq-system, guarded for each watched namespace": test.#AddonRender & _a & {
	expect: {
		components: "rabbitmq-in-use": properties: objects: [{kind: "ConfigMap", metadata: {name: "rabbitmq-in-use", namespace: "rabbitmq-system"}}] @exact()
		components: "rabbitmq-in-use-guard": properties: objects: [{
			kind: "ValidatingAdmissionPolicy"
			metadata: name: "rabbitmq-in-use-rabbitmqclusters"
			spec: {
				failurePolicy: "Fail"
				paramKind: {apiVersion: "rabbitmq.com/v1beta1", kind: "RabbitmqCluster"}
				matchConstraints: resourceRules: [{resources: ["configmaps"], operations: ["DELETE"], resourceNames: ["rabbitmq-in-use"]}]
			}
		}, {
			kind: "ValidatingAdmissionPolicyBinding"
			spec: {
				paramRef: {namespace: "rabbitmq", selector: {}, parameterNotFoundAction: "Allow"}
				matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "rabbitmq-system"
			}
		}] @exact()
	}
}

"installOperator=false installs the crate and the admission policies alone": test.#AddonRender & _a & {
	parameter: installOperator: false
	expect: {
		components: "crate-rabbitmq-operator": _crateDefs
		application: spec: {
			components: [{name: "rabbitmq-policies"}, {name: "crate-rabbitmq-operator"}] @exact()
			policies: [{type: "topology", name: "deploy-rabbitmq-operator"}, {type: "garbage-collect", name: "rabbitmq-gc"}, {name: "addon-components"}, {name: "addon-crates-hub"}, {name: "addon-crates"}] @exact()
		}
	}
}

"the cert-manager dependency comes with the operators only": test.#AddonRender & _a & {
	expect: plan: dependencies: [{name: "cert-manager", version: ">=2.2.0", scenarios: ["operators"]}] @exact()
}

"version takes the one pair the addon carries, and names it": test.#AddonRender & _a & {
	parameter: version: "2.22.0"
	expect: error: =~"version 2.22.0 isn't one this addon installs: it installs 2.23.3"
}

"1.0.0's namespace is accepted and ignored": test.#AddonRender & _a & {
	parameter: namespace: "rabbitmq-operator"
	expect: {
		components: "cluster-operator": properties: objects: [{kind: "Deployment", metadata: namespace: "rabbitmq-system"}] @contains()
		application: spec: components: [{properties: objects: [{metadata: namespace: "rabbitmq-operator"}] @contains()}] @contains() @not()
	}
}

"the CRDs Job fails when the manifests hold another number of CRDs than the pair applies": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^rabbitmq-crds-"
		properties: cmd: ["sh", "-c", =~#"if \[ "\$n" -ne "\$CRD_COUNT" \]; then\n\s*echo "the release manifests hold \$n CRDs[^\n]*"\n\s*exit 1"#]
	}] @contains()
}
