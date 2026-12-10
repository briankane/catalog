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

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}]
	}
}
