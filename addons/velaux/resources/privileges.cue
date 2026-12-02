package main

import "list"

_sa: param["serviceAccountName"]

// The kubeapi datastore keeps VelaUX's records as ConfigMaps in this namespace.
_storeNamespace: *"kubevela" | string
if param["database"] != _|_ {
	_storeNamespace: param["database"]
}

_saSubject: {
	kind:      "ServiceAccount"
	name:      _sa
	namespace: "vela-system"
}

// VelaUX acts for admins, and for its own grants, namespaces and Secrets, in kubevela:ux:admin.
// It binds kubevela:ux:reader, and each cluster's groups as the cluster joins, itself.
_uxAdminBinding: {
	apiVersion: "rbac.authorization.k8s.io/v1"
	kind:       "ClusterRoleBinding"
	metadata: name: "kubevela:ux:admin"
	roleRef: {
		apiGroup: "rbac.authorization.k8s.io"
		kind:     "ClusterRole"
		name:     "cluster-admin"
	}
	subjects: [{
		kind:     "Group"
		name:     "kubevela:ux:admin"
		apiGroup: "rbac.authorization.k8s.io"
	}]
}

// The group VelaUX acted in before kubevela:ux:admin, kept so a VelaUX from before it still works.
_uxBinding: {
	apiVersion: "rbac.authorization.k8s.io/v1"
	kind:       "ClusterRoleBinding"
	metadata: name: "clustergateway:kubevela:ux"
	roleRef: {
		apiGroup: "rbac.authorization.k8s.io"
		kind:     "ClusterRole"
		name:     "cluster-admin"
	}
	subjects: [{
		kind:     "Group"
		name:     "kubevela:ux"
		apiGroup: "rbac.authorization.k8s.io"
	}]
}

// Without impersonation every request runs as the ServiceAccount, so it needs cluster-admin.
_adminObjects: [{
	apiVersion: "rbac.authorization.k8s.io/v1"
	kind:       "ClusterRoleBinding"
	// Named apart from the narrow binding: roleRef is immutable, so switching modes swaps bindings.
	metadata: name: "kubevela:ux:server-admin"
	roleRef: {
		apiGroup: "rbac.authorization.k8s.io"
		kind:     "ClusterRole"
		name:     "cluster-admin"
	}
	subjects: [_saSubject]
}]

// With impersonation the ServiceAccount acts as itself only for its own records and system reads.
_narrowObjects: [
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: "kubevela:ux:server"
		rules: [
			{
				apiGroups: [""]
				resources: ["users", "groups", "serviceaccounts"]
				verbs: ["impersonate"]
			},
			{
				apiGroups: [""]
				resources: ["namespaces"]
				verbs: ["get"]
			},
			// The sync that turns Applications into VelaUX apps.
			{
				apiGroups: ["core.oam.dev"]
				resources: ["applications", "applicationrevisions", "resourcetrackers"]
				verbs: ["get", "list", "watch"]
			},
			// Definitions a project may use, wherever they are defined. KubeVela searches
			// WorkloadDefinitions too for the definition replacing a component type.
			{
				apiGroups: ["core.oam.dev"]
				resources: ["componentdefinitions", "traitdefinitions", "policydefinitions", "workflowstepdefinitions", "sourcedefinitions", "workloaddefinitions", "definitionrevisions"]
				verbs: ["get", "list", "watch"]
			},
			{
				apiGroups: ["cue.oam.dev"]
				resources: ["packages"]
				verbs: ["get", "list", "watch"]
			},
			// Binding the UX group on a cluster as it joins.
			{
				apiGroups: ["cluster.core.oam.dev"]
				resources: ["clustergateways/proxy"]
				verbs: ["get", "create", "update", "delete"]
			},
		]
	},
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRoleBinding"
		metadata: name: "kubevela:ux:server"
		roleRef: {
			apiGroup: "rbac.authorization.k8s.io"
			kind:     "ClusterRole"
			name:     "kubevela:ux:server"
		}
		subjects: [_saSubject]
	},
	// Feature gates, reports, views and templates are ConfigMaps; the lease elects the replica that syncs.
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {
			name:      "kubevela:ux:server"
			namespace: "vela-system"
		}
		rules: [
			{
				apiGroups: [""]
				resources: ["configmaps"]
				verbs: ["get", "list", "watch", "create", "update", "delete"]
			},
			{
				apiGroups: ["core.oam.dev"]
				resources: ["workflows"]
				verbs: ["get", "list", "watch"]
			},
			// The controller's Deployment, for the KubeVela version.
			{
				apiGroups: ["apps"]
				resources: ["deployments"]
				verbs: ["get", "list", "watch"]
			},
			{
				apiGroups: ["coordination.k8s.io"]
				resources: ["leases"]
				verbs: ["create"]
			},
			{
				apiGroups: ["coordination.k8s.io"]
				resources: ["leases"]
				resourceNames: ["apiserver-lock"]
				verbs: ["get", "update"]
			},
			// The serving Secret, made on the first start; a create cannot be limited by name.
			if param["serviceTLS"] || param["joinLocalPortal"] {
				apiGroups: [""]
				resources: ["secrets"]
				verbs: ["create"]
			},
			if param["serviceTLS"] || param["joinLocalPortal"] {
				apiGroups: [""]
				resources: ["secrets"]
				resourceNames: [tlsSecret]
				verbs: ["get", "update"]
			},
			// The portal on this cluster's join token and serving Secret.
			if param["joinLocalPortal"] {
				apiGroups: [""]
				resources: ["secrets"]
				resourceNames: [_localJoinSecret, _localPortalCASecret]
				verbs: ["get"]
			},
		]
	},
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {
			name:      "kubevela:ux:server"
			namespace: "vela-system"
		}
		roleRef: {
			apiGroup: "rbac.authorization.k8s.io"
			kind:     "Role"
			name:     "kubevela:ux:server"
		}
		subjects: [_saSubject]
	},
]

// The datastore namespace is made by the addon, so the ServiceAccount needs no right to create namespaces.
_storeObjects: *[] | [...]
if param["dbType"] == "kubeapi" {
	_storeObjects: [
		{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {
				name:      "kubevela:ux:store"
				namespace: _storeNamespace
			}
			rules: [{
				apiGroups: [""]
				resources: ["configmaps"]
				verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
			}]
		},
		{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {
				name:      "kubevela:ux:store"
				namespace: _storeNamespace
			}
			roleRef: {
				apiGroup: "rbac.authorization.k8s.io"
				kind:     "Role"
				name:     "kubevela:ux:store"
			}
			subjects: [_saSubject]
		},
	]
}

_serverObjects: *_narrowObjects | _
if !param["enableImpersonation"] {
	_serverObjects: _adminObjects
}

// The datastore namespace is its own component, made before the grants in it
// are checked. It is kept when the addon is disabled, with the records in it,
// and taken back when the addon, or the Helm chart's release before it, left it.
storeNamespace: *[] | [...]
storePolicies: *[] | [...]
if param["dbType"] == "kubeapi" {
	storeNamespace: [{
		type: "k8s-objects"
		name: "velaux-store-namespace"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: name: _storeNamespace
		}]
	}]
	storePolicies: [{
		type: "garbage-collect"
		name: "keep-store"
		properties: rules: [{selector: componentNames: ["velaux-store-namespace"], strategy: "never"}]
	}, {
		type: "take-over"
		name: "adopt-store"
		properties: rules: [{selector: componentNames: ["velaux-store-namespace"]}]
	}]
}

additionalPrivileges: {
	type: "k8s-objects"
	name: "velaux-additional-privileges"
	if param["dbType"] == "kubeapi" {
		dependsOn: ["velaux-store-namespace"]
	}
	properties: objects: list.Concat([[
		_uxAdminBinding,
		_uxBinding,
		{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {
				name:      _sa
				namespace: "vela-system"
			}
			secrets: [
				{
					name: _sa + "-token"
				},
			]
		},
		{
			apiVersion: "v1"
			kind:       "Secret"
			metadata: {
				name:      _sa + "-token"
				namespace: "vela-system"
				annotations: "kubernetes.io/service-account.name": _sa
			}
			type: "kubernetes.io/service-account-token"
		},
	], _serverObjects, _storeObjects])
}
