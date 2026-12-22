package main

// #OperatorAccess is what the chart's own Role grants the operator (ps-operator 1.3.0, templates/role.yaml), as the
// addon binds it: watched in each namespace it runs clusters in, and own in its own namespace, where its cache reads
// every kind it handles but it writes only its lease, its ConfigMaps and events.
#OperatorAccess: {
	let All = ["create", "delete", "get", "list", "patch", "update", "watch"]
	let Read = ["get", "list", "watch"]
	watched: [
		{apiGroups: [""], resources: ["configmaps", "persistentvolumeclaims", "secrets", "serviceaccounts", "services"], verbs: All},
		{apiGroups: [""], resources: ["pods", "pods/exec"], verbs: ["create", "delete", "deletecollection", "get", "list", "patch", "update", "watch"]},
		{apiGroups: ["", "events.k8s.io"], resources: ["events"], verbs: ["create", "get", "list", "patch", "watch"]},
		{apiGroups: ["apps"], resources: ["deployments", "statefulsets"], verbs: All},
		{apiGroups: ["batch"], resources: ["jobs"], verbs: All},
		{apiGroups: ["cert-manager.io", "certmanager.k8s.io"], resources: ["certificates", "issuers"], verbs: ["create", "delete", "deletecollection", "get", "list", "patch", "update", "watch"]},
		{apiGroups: ["coordination.k8s.io"], resources: ["leases"], verbs: All},
		{apiGroups: ["policy"], resources: ["poddisruptionbudgets", "poddisruptionbudgets/finalizers"], verbs: All},
		{apiGroups: ["ps.percona.com"], resources: ["perconaservermysqlbackups", "perconaservermysqlbackups/finalizers", "perconaservermysqlbackups/status", "perconaservermysqlclustersets", "perconaservermysqlclustersets/finalizers", "perconaservermysqlclustersets/status", "perconaservermysqlrestores", "perconaservermysqlrestores/finalizers", "perconaservermysqlrestores/status", "perconaservermysqls", "perconaservermysqls/finalizers", "perconaservermysqls/status"], verbs: All},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["rolebindings", "roles"], verbs: All},
	]
	own: [
		for r in watched {apiGroups: r.apiGroups, resources: [for x in r.resources if x !~ "/" {x}], verbs: Read},
		{apiGroups: [""], resources: ["configmaps"], verbs: All},
		{apiGroups: ["coordination.k8s.io"], resources: ["leases"], verbs: All},
		{apiGroups: [""], resources: ["events"], verbs: ["create", "patch"]},
	]
}
