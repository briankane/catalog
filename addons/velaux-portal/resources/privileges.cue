package main

import "list"

_sa: param["serviceAccountName"]

// The kubeapi datastore keeps the portal's records as ConfigMaps in this namespace.
_storeNamespace: *"velaux-portal" | string
if param["database"] != _|_ {
	_storeNamespace: param["database"]
}

_saSubject: {
	kind:      "ServiceAccount"
	name:      _sa
	namespace: "vela-system"
}

// A portal has no KubeVela to read: in vela-system it reads the dex config,
// its group mappings and KubeVela's published gates, keeps its branding, and holds the lease that picks the replica polling release watches.
_dexConfigSecret: *param["dexConfigSecret"] | "velaux-portal-dex-config"

_portalSecrets: list.Concat([
	[_dexConfigSecret],
	[if _serveTLS {tlsSecret}],
	[if param["localHub"] {localHubTokenSecret}],
	[if param["initAdminSecret"] != _|_ {param["initAdminSecret"]}],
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
			// Its branding, made empty by the addon.
			{
				apiGroups: [""]
				resources: ["configmaps"]
				resourceNames: [brandingConfigMap]
				verbs: ["update"]
			},
			// Its Dex config, serving and local hub join Secrets, made empty by the addon; a
			// create cannot be limited by name, and would let it mint a token for any
			// ServiceAccount here. Nothing else in vela-system is read, as on a cluster shared
			// with a hub that includes KubeVela's cluster credentials.
			{
				apiGroups: [""]
				resources: ["secrets"]
				resourceNames: _portalSecrets
				verbs: ["get", "update"]
			},
			// The lease picking the replica that polls release watches, made by the addon.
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
if param["dbType"] == "kubeapi" {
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
// are checked. It is kept when the addon is disabled, with the records in it,
// and taken back when the addon, or the Helm chart's release before it, left it.
storeNamespace: *[] | [...]
storePolicies: *[] | [...]
if param["dbType"] == "kubeapi" {
	storeNamespace: [{
		type: "k8s-objects"
		name: "velaux-portal-store-namespace"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: name: _storeNamespace
		}]
	}]
	storePolicies: [{
		type: "garbage-collect"
		name: "keep-store"
		properties: rules: [{selector: componentNames: ["velaux-portal-store-namespace"], strategy: "never"}]
	}, {
		type: "take-over"
		name: "adopt-store"
		properties: rules: [{selector: componentNames: ["velaux-portal-store-namespace"]}]
	}]
}

additionalPrivileges: {
	type: "k8s-objects"
	name: "velaux-portal-additional-privileges"
	if param["dbType"] == "kubeapi" {
		dependsOn: ["velaux-portal-store-namespace"]
	}

	// No long-lived token: the pod signs in with its projected one.
	properties: objects: list.Concat([[
		{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {
				name:      _sa
				namespace: "vela-system"
			}
		},
	], _serverObjects, _storeObjects])
}
