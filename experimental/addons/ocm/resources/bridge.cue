package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// The bridge registers OCM's clusters with KubeVela: a controller on the hub, and what it pushes to each cluster once.
_hub: parameter.bridge.hubName
// Every identity KubeVela acts as on a cluster starts with it.
_prefix: "kubevela:hub:\(_hub):"
_bridgeSA: "system:serviceaccount:vela-system:ocm-bridge"
// Where the managed-serviceaccount agent makes the ServiceAccount, on each cluster.
_msaNamespace: "open-cluster-management-agent-addon"
// Where cluster-proxy's agent runs, on each cluster.
_agentNamespace: "open-cluster-management-cluster-proxy"
_label: "ocm.addons.kubevela.io/bridge"
_aggregate: "ocm.addons.kubevela.io/bridge-of"

// _protected matches the namespaces on a cluster a tenant is never given.
_protected: "^(default|kube-.*|open-cluster-management.*)$"

// _push are the entries the controller pushes to each cluster, each once: the impersonate-only role, a role per
// tenant, and each tenant's namespaces and bindings. id is the ManifestWork's resourceIdentifier for each.
_push: {
	base: [{
		manifest: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: name: "kubevela-bridge"
			// Holds what the tenant roles allow, and nothing else: deleting a tenant role takes it away.
			aggregationRule: clusterRoleSelectors: [{matchLabels: {(_aggregate): _hub}}]
		}
		id: {group: "rbac.authorization.k8s.io", resource: "clusterroles", name: "kubevela-bridge"}
	}, {
		manifest: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: "kubevela-bridge"
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "kubevela-bridge"}
			subjects: [{kind: "ServiceAccount", name: "kubevela-bridge", namespace: _msaNamespace}]
		}
		id: {group: "rbac.authorization.k8s.io", resource: "clusterrolebindings", name: "kubevela-bridge"}
	}]
	// KubeVela's own identity, for discovery: impersonating it is allowed, and nothing is bound to it.
	"tenant/kubevela": [{
		manifest: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: {name: "kubevela-bridge:kubevela", labels: {(_aggregate): _hub}}
			rules: [{apiGroups: [""], resources: ["users"], verbs: ["impersonate"], resourceNames: ["\(_prefix)kubevela"]}]
		}
		id: {group: "rbac.authorization.k8s.io", resource: "clusterroles", name: "kubevela-bridge:kubevela"}
	}]
	for t in parameter.bridge.tenants {
		"tenant/\(t.name)": [{
			manifest: {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "ClusterRole"
				metadata: {name: "kubevela-bridge:\(t.name)", labels: {(_aggregate): _hub}}
				rules: [{apiGroups: [""], resources: ["users"], verbs: ["impersonate"], resourceNames: ["\(_prefix)\(t.name)"]}]
			}
			id: {group: "rbac.authorization.k8s.io", resource: "clusterroles", name: "kubevela-bridge:\(t.name)"}
		}]
		for ns in t.namespaces {
			"ns/\(ns)": [{
				manifest: {apiVersion: "v1", kind: "Namespace", metadata: name: ns}
				id: {group: "", resource: "namespaces", name: ns}
			}]
			"rb/\(t.name)/\(ns)": [{
				manifest: {
					apiVersion: "rbac.authorization.k8s.io/v1"
					kind:       "RoleBinding"
					metadata: {name: "kubevela-bridge:\(t.name)", namespace: ns}
					roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: t.role}
					subjects: [{apiGroup: "rbac.authorization.k8s.io", kind: "User", name: "\(_prefix)\(t.name)"}]
				}
				id: {group: "rbac.authorization.k8s.io", resource: "rolebindings", name: "kubevela-bridge:\(t.name)", namespace: ns}
			}]
		}
	}
	if parameter.agentEgressCIDRs != _|_ {
		netpol: [{
			manifest: {apiVersion: "v1", kind: "Namespace", metadata: name: _agentNamespace}
			id: {group: "", resource: "namespaces", name: _agentNamespace}
		}, {
			manifest: {
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: {name: "kubevela-bridge-agent-egress", namespace: _agentNamespace}
				spec: {
					podSelector: {}
					policyTypes: ["Egress"]
					egress: [
						{ports: [{protocol: "UDP", port: 53}, {protocol: "TCP", port: 53}]},
						{to: [for c in parameter.agentEgressCIDRs {ipBlock: cidr: c}]},
					]
				}
			}
			id: {group: "networking.k8s.io", resource: "networkpolicies", name: "kubevela-bridge-agent-egress", namespace: _agentNamespace}
		}]
	}
}

// _proxyConfig maps each tenant's hub identities to its user on the clusters, and KubeVela's controller to a user of its
// own with no rights beyond discovery. A request matching none is sent as itself, which the clusters let impersonate
// nothing.
_proxyConfig: {
	apiVersion: "cluster.core.oam.dev/v1alpha1"
	kind:       "ClusterGatewayProxyConfiguration"
	spec: clientIdentityExchanger: rules: [
		{
			name: "kubevela"
			type: "StaticMappingIdentityExchanger"
			source: user: "system:serviceaccount:vela-system:\(parameter.bridge.kubevelaServiceAccount)"
			target: user: "\(_prefix)kubevela"
		},
		for t in parameter.bridge.tenants for r in [
			if t.users != _|_ for i, u in t.users {name: "\(t.name)-user-\(i)", source: user: u},
			if t.groups != _|_ for i, g in t.groups {name: "\(t.name)-group-\(i)", source: group: g},
			if t.serviceAccountNamespaces != _|_ for i, n in t.serviceAccountNamespaces {
				name: "\(t.name)-serviceaccounts-\(i)", source: userPattern: "^system:serviceaccount:\(n):[^:]+$"
			},
		] {
			r
			type: "StaticMappingIdentityExchanger"
			target: user: "\(_prefix)\(t.name)"
		},
	]
}

_bridgeConfig: {
	namespace:    parameter.namespace
	placement:    "kubevela-bridge"
	hubName:      _hub
	endpointType: [if parameter.bridge.endpoint == "ClusterProxy" {"ClusterProxy"}, "Const"][0]
	proxyConfig:  json.Marshal(_proxyConfig)
	validity:     parameter.bridge.tokenValidity
	interval:     parameter.interval
	proxy: namespace: parameter.namespace
	entries: _push
}

// The admission policy holding the controller to what it makes, beyond what RBAC can say.
_bridgePolicy: {
	let Ours = "has(object.metadata.labels) && '\(_label)' in object.metadata.labels"
	let OldOurs = "has(oldObject.metadata.labels) && '\(_label)' in oldObject.metadata.labels"
	let Manifest = strings.Join([
		"(m.kind == 'ClusterRole' && m.metadata.name == 'kubevela-bridge' && !has(m.rules) && m.aggregationRule.clusterRoleSelectors == [{'matchLabels': {'\(_aggregate)': '\(_hub)'}}])",
		"(m.kind == 'ClusterRole' && m.metadata.name.startsWith('kubevela-bridge:') && m.metadata.labels['\(_aggregate)'] == '\(_hub)' && !has(m.aggregationRule) && m.rules.all(r, r.apiGroups == [''] && r.resources == ['users'] && r.verbs == ['impersonate'] && has(r.resourceNames) && r.resourceNames.all(n, n.startsWith('\(_prefix)'))))",
		"(m.kind == 'ClusterRoleBinding' && m.metadata.name == 'kubevela-bridge' && m.roleRef.kind == 'ClusterRole' && m.roleRef.name == 'kubevela-bridge' && m.subjects == [{'kind': 'ServiceAccount', 'name': 'kubevela-bridge', 'namespace': '\(_msaNamespace)'}])",
		"(m.kind == 'RoleBinding' && m.roleRef.kind == 'ClusterRole' && m.roleRef.name in ['edit', 'admin', 'view'] && m.subjects.all(s, s.kind == 'User' && s.name.startsWith('\(_prefix)')) && !(m.metadata.namespace.matches('\(_protected)')))",
		"(m.kind == 'Namespace' && !(m.metadata.name.matches('\(_protected)')))",
		"(m.kind == 'Namespace' && m.metadata.name == '\(_agentNamespace)' && !has(m.metadata.labels) && !has(m.spec))",
		"(m.kind == 'NetworkPolicy' && m.metadata.name == 'kubevela-bridge-agent-egress' && m.metadata.namespace == '\(_agentNamespace)')",
	], " || ")
	validations: [{
		expression: "request.resource.resource != 'secrets' || (request.operation == 'DELETE' || (\(Ours) && object.metadata.labels['\(_label)'] in ['cluster', 'proxy-client'])) && (request.operation == 'CREATE' || \(OldOurs))"
		message:    "the ocm bridge writes and deletes only the cluster Secrets it labelled"
	}, {
		expression: "request.resource.resource != 'secrets' || request.operation == 'DELETE' || object.metadata.labels['\(_label)'] != 'cluster' || object.metadata.labels['cluster.core.oam.dev/cluster-credential-type'] == 'ServiceAccountToken'"
		message:    "the ocm bridge's cluster Secrets hold ServiceAccount tokens only"
	}, {
		expression: "request.resource.resource != 'secrets' || request.operation == 'DELETE' || object.metadata.labels['\(_label)'] != 'proxy-client' || object.metadata.name == 'kubevela-cluster-proxy-client'"
		message:    "the ocm bridge's proxy client Secret is kubevela-cluster-proxy-client"
	}, {
		expression: "request.resource.resource != 'configmaps' || request.name == 'ocm-bridge-record'"
		message:    "the ocm bridge makes one ConfigMap, ocm-bridge-record"
	}, {
		expression: "request.resource.resource != 'managedserviceaccounts' || (request.name == 'kubevela-bridge' && (request.operation == 'DELETE' || duration(object.spec.rotation.validity) <= duration('24h')))"
		message:    "the ocm bridge asks for one ManagedServiceAccount, kubevela-bridge, with a token lasting 24h at most"
	}, {
		expression: "request.resource.resource != 'managedclusteraddons' || (request.name == 'managed-serviceaccount' && (request.operation == 'CREATE' ? \(Ours) : \(OldOurs)))"
		message:    "the ocm bridge installs and removes only the managed-serviceaccount agents it labelled"
	}, {
		expression: "request.resource.resource != 'manifestworks' || (request.name == 'kubevela-bridge-rbac' && (request.operation == 'DELETE' || (object.spec.deleteOption.propagationPolicy == 'Orphan' && object.spec.workload.manifests.all(m, \(Manifest)))))"
		message:    "the ocm bridge pushes only the impersonate-only RBAC, its tenants' bindings and namespaces, and the agent's egress policy, through kubevela-bridge-rbac, orphaned"
	}]
}

// KubeVela's controller reads the PlacementDecisions the placement-decision source lists, in an Application's namespace.
_decisionReader: [{
	apiVersion: "rbac.authorization.k8s.io/v1"
	kind:       "ClusterRole"
	metadata: name: "kubevela:ocm-placement-decisions"
	rules: [{apiGroups: ["cluster.open-cluster-management.io"], resources: ["placementdecisions"], verbs: ["get", "list"]}]
}, {
	apiVersion: "rbac.authorization.k8s.io/v1"
	kind:       "ClusterRoleBinding"
	metadata: name: "kubevela:ocm-placement-decisions"
	roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "kubevela:ocm-placement-decisions"}
	subjects: [{kind: "ServiceAccount", name: parameter.bridge.kubevelaServiceAccount, namespace: "vela-system"}]
}]

_bridgeObjects: [
	{
		apiVersion: "v1"
		kind:       "ServiceAccount"
		metadata: {name: "ocm-bridge", namespace: "vela-system"}
	},
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: "kubevela:ocm-bridge"
		rules: [
			// The token OCM writes into each cluster's namespace on the hub, by name.
			{apiGroups: [""], resources: ["secrets"], verbs: ["get"], resourceNames: ["kubevela-bridge"]},
			{apiGroups: ["authentication.open-cluster-management.io"], resources: ["managedserviceaccounts"], verbs: ["create", "get", "patch", "delete"]},
			{apiGroups: ["addon.open-cluster-management.io"], resources: ["managedclusteraddons"], verbs: ["create", "get", "delete"]},
			{apiGroups: ["work.open-cluster-management.io"], resources: ["manifestworks"], verbs: ["create", "get", "delete"]},
			{apiGroups: ["cluster.open-cluster-management.io"], resources: ["managedclusters"], verbs: ["get", "list"]},
		]
	},
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRoleBinding"
		metadata: name: "kubevela:ocm-bridge"
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "kubevela:ocm-bridge"}
		subjects: [{kind: "ServiceAccount", name: "ocm-bridge", namespace: "vela-system"}]
	},
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: "kubevela:ocm-bridge", namespace: "vela-system"}
		// Writes and deletes, never reads: no Secret in vela-system is ever read by the bridge.
		rules: [{apiGroups: [""], resources: ["secrets"], verbs: ["create", "patch", "delete"]}]
	},
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: "kubevela:ocm-bridge", namespace: "vela-system"}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "kubevela:ocm-bridge"}
		subjects: [{kind: "ServiceAccount", name: "ocm-bridge", namespace: "vela-system"}]
	},
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: "kubevela:ocm-bridge", namespace: parameter.namespace}
		rules: [
			{apiGroups: ["cluster.open-cluster-management.io"], resources: ["placementdecisions"], verbs: ["list"]},
			{apiGroups: [""], resources: ["configmaps"], verbs: ["create"]},
			{apiGroups: [""], resources: ["configmaps"], verbs: ["get", "patch"], resourceNames: ["ocm-bridge-record"]},
			// cluster-proxy's client certificate and CA, for cluster-gateway's tunnel.
			if parameter.bridge.endpoint == "ClusterProxy" {apiGroups: [""], resources: ["secrets"], verbs: ["get"], resourceNames: ["proxy-client", "proxy-server-ca"]},
		]
	},
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: "kubevela:ocm-bridge", namespace: parameter.namespace}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "kubevela:ocm-bridge"}
		subjects: [{kind: "ServiceAccount", name: "ocm-bridge", namespace: "vela-system"}]
	},
	{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicy"
		metadata: name: "kubevela-ocm-bridge"
		spec: {
			failurePolicy: "Fail"
			matchConstraints: resourceRules: [
				{apiGroups: [""], apiVersions: ["v1"], operations: ["CREATE", "UPDATE", "DELETE"], resources: ["secrets", "configmaps"]},
				{apiGroups: ["authentication.open-cluster-management.io"], apiVersions: ["*"], operations: ["CREATE", "UPDATE", "DELETE"], resources: ["managedserviceaccounts"]},
				{apiGroups: ["addon.open-cluster-management.io"], apiVersions: ["*"], operations: ["CREATE", "UPDATE", "DELETE"], resources: ["managedclusteraddons"]},
				{apiGroups: ["work.open-cluster-management.io"], apiVersions: ["*"], operations: ["CREATE", "UPDATE", "DELETE"], resources: ["manifestworks"]},
			]
			matchConditions: [{name: "bridge", expression: "request.userInfo.username == '\(_bridgeSA)'"}]
			validations: _bridgePolicy.validations
		}
	},
	{
		apiVersion: "admissionregistration.k8s.io/v1"
		kind:       "ValidatingAdmissionPolicyBinding"
		metadata: name: "kubevela-ocm-bridge"
		spec: {policyName: "kubevela-ocm-bridge", validationActions: ["Deny"]}
	},
	{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: "ocm-bridge", namespace: "vela-system"}
		data: {
			"bridge-controller.sh": _bridgeScript
			"config.json":          json.Marshal(_bridgeConfig)
		}
	},
	{
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: "ocm-bridge", namespace: "vela-system", labels: app: "ocm-bridge"}
		spec: {
			// One at a time: two would race to push and record.
			replicas: 1
			strategy: type: "Recreate"
			selector: matchLabels: app: "ocm-bridge"
			template: {
				metadata: {
					labels: app: "ocm-bridge"
					// A changed config restarts it.
					annotations: "ocm.addons.kubevela.io/config": strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(_bridgeConfig)+_bridgeScript)), 0, 16)
				}
				spec: {
					serviceAccountName: "ocm-bridge"
					securityContext: {runAsNonRoot: true, runAsUser: 65534, runAsGroup: 65534, seccompProfile: type: "RuntimeDefault"}
					containers: [{
						name:  "bridge"
						image: parameter.bridgeImage
						command: ["bash", "/etc/ocm-bridge/bridge-controller.sh"]
						env: [{name: "HOME", value: "/tmp"}, {name: "CONFIG", value: "/etc/ocm-bridge/config.json"}]
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
						resources: requests: {cpu: "10m", memory: "32Mi"}
						volumeMounts: [{name: "config", mountPath: "/etc/ocm-bridge", readOnly: true}, {name: "tmp", mountPath: "/tmp"}]
					}]
					volumes: [{name: "config", configMap: name: "ocm-bridge"}, {name: "tmp", emptyDir: {}}]
				}
			}
		}
	},
]
