package main

import "list"

_sa: parameter["serviceAccountName"]

// The kubeapi datastore keeps VelaUX's records as ConfigMaps in this namespace.
_storeNamespace: *"kubevela" | string
if parameter["database"] != _|_ {
	_storeNamespace: parameter["database"]
}

_saSubject: {
	kind:      "ServiceAccount"
	name:      _sa
	namespace: "vela-system"
}

// The group VelaUX impersonates for admins and pages outside a project.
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
				resources: ["applications", "resourcetrackers"]
				verbs: ["get", "list", "watch"]
			},
			// Definitions a project may use, wherever they are defined.
			{
				apiGroups: ["core.oam.dev"]
				resources: ["componentdefinitions", "traitdefinitions", "policydefinitions", "workflowstepdefinitions", "sourcedefinitions", "definitionrevisions"]
				verbs: ["get", "list", "watch"]
			},
			{
				apiGroups: ["cue.oam.dev"]
				resources: ["packages"]
				verbs: ["get", "list", "watch"]
			},
			// A pipeline run's context: the workflow library reads it without the request's user.
			{
				apiGroups: [""]
				resources: ["configmaps"]
				verbs: ["get"]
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

// The datastore namespace exists before VelaUX starts, so the ServiceAccount needs no right to create namespaces.
_storeObjects: *[] | [...]
if parameter["dbType"] == "kubeapi" {
	_storeObjects: [
		{
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: name: _storeNamespace
		},
		{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {
				name:      "kubevela:ux:store"
				namespace: _storeNamespace
			}
			rules: list.Concat([[{
				apiGroups: [""]
				resources: ["configmaps"]
				verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
			}], _storeSecrets])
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

// A portal has no KubeVela to read: it reads the dex config and its own
// customisation in vela-system, and keeps its Secrets in its datastore namespace.
_portalObjects: [
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {
			name:      "kubevela:ux:portal"
			namespace: "vela-system"
		}
		rules: [
			{
				apiGroups: [""]
				resources: ["configmaps"]
				verbs: ["get", "list", "watch"]
			},
			{
				apiGroups: [""]
				resources: ["secrets"]
				resourceNames: ["dex-config"]
				verbs: ["get"]
			},
		]
	},
	{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {
			name:      "kubevela:ux:portal"
			namespace: "vela-system"
		}
		roleRef: {
			apiGroup: "rbac.authorization.k8s.io"
			kind:     "Role"
			name:     "kubevela:ux:portal"
		}
		subjects: [_saSubject]
	},
]

_serverObjects: *_narrowObjects | _
if !parameter["enableImpersonation"] {
	_serverObjects: _adminObjects
}
if parameter["mode"] == "portal" {
	_serverObjects: _portalObjects
}

// A portal's hub keys, signing key and users' sign-ins are Secrets in its
// datastore namespace, which nothing else is granted.
_storeSecrets: *[] | [...]
if parameter["mode"] == "portal" {
	_storeSecrets: [{
		apiGroups: [""]
		resources: ["secrets"]
		verbs: ["get", "list", "watch", "create", "update", "delete"]
	}]
}

additionalPrivileges: {
	type: "k8s-objects"
	name: "velaux-additional-privileges"
	properties: objects: list.Concat([[
		if parameter["mode"] == "hub" {_uxBinding},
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
