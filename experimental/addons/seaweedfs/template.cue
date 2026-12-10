package main

_install: {
	name:      "seaweedfs"
	namespace: "seaweedfs"
	chart: {
		source:     "seaweedfs-operator"
		repoURL:    "https://seaweedfs.github.io/seaweedfs-operator/helm"
		version:    parameter.version
		minVersion: "0.2.2"
	}
	values: {
		fullnameOverride: *"seaweedfs-operator" | _
		// Every namespace: Applications make their stores and buckets in their own.
		rbac: clusterWide: *true | _
		replicaCount: *parameter.replicas | _
		serviceMonitor: enabled:   *parameter.monitoring | _
		grafanaDashboard: enabled: *parameter.monitoring | _
		// Also grants the operator what the CSI controller needs, cluster-wide.
		csiDriver: enabled: *parameter.csi | _
		if parameter.resources != _|_ {
			resources: *parameter.resources | _
		}
	}
}

// The chart's CSI rules grant delete but not deletecollection, which the operator's CSI clean-up calls on the
// ClusterRoles and bindings it made, so a SeaweedCSIDriver is never released from its finalizer without this grant.
_csiCleanup: {
	let Name = "\(_install._values.fullnameOverride)-csi-cleanup"
	name: "csi-cleanup"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRole"
		metadata: name: Name
		rules: [{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles", "clusterrolebindings"], verbs: ["deletecollection"]}]
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "ClusterRoleBinding"
		metadata: name: Name
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: Name}
		subjects: [{kind: "ServiceAccount", name: _install._values.fullnameOverride, namespace: _install.namespace}]
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, if parameter.chartInstall && parameter.csi {_csiCleanup}]
		policies: [for p in _install.policies {p}]
	}
}
