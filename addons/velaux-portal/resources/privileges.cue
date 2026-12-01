package main

import "list"

_sa: parameter["serviceAccountName"]

// The kubeapi datastore keeps the portal's records as ConfigMaps in this namespace.
_storeNamespace: *"velaux-portal" | string
if parameter["database"] != _|_ {
	_storeNamespace: parameter["database"]
}

_saSubject: {
	kind:      "ServiceAccount"
	name:      _sa
	namespace: "vela-system"
}

// A portal has no KubeVela to read: in vela-system it reads the dex config,
// its group mappings and KubeVela's published gates, keeps its branding, and holds the lease that picks the replica polling release watches.
_portalSecrets: list.Concat([
	[*parameter["dexConfigSecret"] | "dex-config"],
	[if _serveTLS {tlsSecret}],
	[if parameter["localHub"] {localHubTokenSecret}],
	[if parameter["initAdminSecret"] != _|_ {parameter["initAdminSecret"]}],
])

_serverObjects: [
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
			// Its branding, made on the first save; a create cannot be limited by name.
			{
				apiGroups: [""]
				resources: ["configmaps"]
				verbs: ["create"]
			},
			{
				apiGroups: [""]
				resources: ["configmaps"]
				resourceNames: [brandingConfigMap]
				verbs: ["update"]
			},
			// dex-config, its serving Secret and the local hub's join token, each made on first
			// use; a create cannot be limited by name. Nothing else in vela-system is read, as on
			// a cluster shared with a hub that includes KubeVela's cluster credentials.
			{
				apiGroups: [""]
				resources: ["secrets"]
				verbs: ["create"]
			},
			{
				apiGroups: [""]
				resources: ["secrets"]
				resourceNames: _portalSecrets
				verbs: ["get", "update"]
			},
			{
				apiGroups: ["coordination.k8s.io"]
				resources: ["leases"]
				verbs: ["create"]
			},
			{
				apiGroups: ["coordination.k8s.io"]
				resources: ["leases"]
				resourceNames: ["apiserver-lock-release-watches"]
				verbs: ["get", "update"]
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

// The datastore namespace exists before the portal starts, so the ServiceAccount
// needs no right to create namespaces. Hub keys and users' sign-ins are Secrets
// there, which nothing else is granted.
_storeObjects: *[] | [...]
if parameter["dbType"] == "kubeapi" {
	_storeObjects: [
		{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {
				name:      "kubevela:ux:portal-store"
				namespace: _storeNamespace
			}
			rules: [
				{
					apiGroups: [""]
					resources: ["configmaps"]
					verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
				},
				{
					apiGroups: [""]
					resources: ["secrets"]
					verbs: ["get", "list", "watch", "create", "update", "delete"]
				},
			]
		},
		{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {
				name:      "kubevela:ux:portal-store"
				namespace: _storeNamespace
			}
			roleRef: {
				apiGroup: "rbac.authorization.k8s.io"
				kind:     "Role"
				name:     "kubevela:ux:portal-store"
			}
			subjects: [_saSubject]
		},
	]
}

// The datastore namespace is its own component, made before the grants in it
// are checked.
storeNamespace: *[] | [...]
if parameter["dbType"] == "kubeapi" {
	storeNamespace: [{
		type: "k8s-objects"
		name: "velaux-portal-store-namespace"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: name: _storeNamespace
		}]
	}]
}

additionalPrivileges: {
	type: "k8s-objects"
	name: "velaux-portal-additional-privileges"
	if parameter["dbType"] == "kubeapi" {
		dependsOn: ["velaux-portal-store-namespace"]
	}
	properties: objects: list.Concat([[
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
