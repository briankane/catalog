import "vela/kube"

parameter: {}

_owned: {
	labels: "app.kubernetes.io/managed-by": "Helm"
	annotations: {
		"meta.helm.sh/release-name":      "vela-workflow"
		"meta.helm.sh/release-namespace": context.namespace
	}
}

stamp: {
	for o in [
		{apiVersion: "apps/v1", kind: "Deployment", name: "vela-workflow"},
		{apiVersion: "v1", kind: "ServiceAccount", name: "vela-workflow"},
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "Role", name: "vela-workflow:leader-election-role"},
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "RoleBinding", name: "vela-workflow:leader-election-rolebinding"},
	] {
		"\(o.kind) \(o.name)": kube.#Patch & {$params: {
			value: {apiVersion: o.apiVersion, kind: o.kind, metadata: {name: o.name, namespace: context.namespace}}
			patch: metadata: _owned
		}}
	}
	"ClusterRoleBinding vela-workflow:manager-rolebinding": kube.#Patch & {$params: {
		value: {apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRoleBinding", metadata: name: "vela-workflow:manager-rolebinding"}
		patch: metadata: _owned
	}}
}
