import "vela/test"

"installs the SeaweedFS operator, watching every namespace": test.#AddonRender & {
	addon: ".."
	expect: components: seaweedfs: {
		type: "helmchart"
		properties: {
			chart: {source: "seaweedfs-operator", repoURL: "https://seaweedfs.github.io/seaweedfs-operator/helm", version: "0.2.2"}
			release: {name: "seaweedfs", namespace: "seaweedfs"}
			values: {
				fullnameOverride: "seaweedfs-operator"
				rbac: clusterWide: true
				replicaCount: 1
				serviceMonitor: enabled:   false
				grafanaDashboard: enabled: false
				resources?: _|_
			}
		}
	}
}

"chartInstall false installs the definitions alone, for an operator already running": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: components: {"crate-seaweedfs": _} @exact()
}

"replicas sets the operator's": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: seaweedfs: properties: values: replicaCount: 2
}

"monitoring turns on the ServiceMonitor and the Grafana dashboard": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: seaweedfs: properties: values: {serviceMonitor: enabled: true, grafanaDashboard: enabled: true}
}

"resources reach the operator's pod": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "200m", memory: "64Mi"}, limits: memory: "256Mi"}
	expect: components: seaweedfs: properties: values: resources: {requests: {cpu: "200m", memory: "64Mi"}, limits: memory: "256Mi"} @exact()
}

"values win over the parameters": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {replicaCount: 3, rbac: clusterWide: false}}
	expect: components: seaweedfs: properties: values: {replicaCount: 3, rbac: clusterWide: false}
}

"installWith flux renders a HelmRelease": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: seaweedfs: {
		type: "k8s-objects"
		properties: objects: [{kind: "HelmRepository", spec: url: "https://seaweedfs.github.io/seaweedfs-operator/helm"}, {
			kind: "HelmRelease"
			spec: {
				releaseName:     "seaweedfs"
				targetNamespace: "seaweedfs"
				chart: spec: {chart: "seaweedfs-operator", version: "0.2.2"}
				values: rbac: clusterWide: true
			}
		}]
	}
}

"installWith argo renders an Argo CD Application": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: seaweedfs: {
		type: "k8s-objects"
		properties: objects: [{
			kind: "Application"
			spec: {
				source: {repoURL: "https://seaweedfs.github.io/seaweedfs-operator/helm", chart: "seaweedfs-operator", targetRevision: "0.2.2"}
				destination: namespace: "seaweedfs"
			}
		}]
	}
}

"takes a range within the major": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.2.2"
	expect: components: seaweedfs: properties: chart: version: "~0.2.2"
}

"refuses a range starting below 0.2.2": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.2.1"
	expect: error: =~"0.2.1"
}

"refuses a version it cannot read": test.#AddonRender & {
	addon: ".."
	parameter: version: "latest"
	expect: error: =~"parameter.version: \"latest\" is not a version or a version range"
}

"leaves the CSI controller off by default": test.#AddonRender & {
	addon: ".."
	expect: components: {
		seaweedfs: properties: values: csiDriver: enabled: false
		"csi-cleanup"?: _|_
	}
}

"csi turns on the operator's CSI controller, for the csi-driver component": test.#AddonRender & {
	addon: ".."
	parameter: csi: true
	expect: components: seaweedfs: properties: values: csiDriver: enabled: true
}

"csi grants the operator the deletecollection its CSI clean-up needs, which the chart leaves out": test.#AddonRender & {
	addon: ".."
	parameter: csi: true
	expect: components: "csi-cleanup": {
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: name: "seaweedfs-operator-csi-cleanup"
			rules: [{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles", "clusterrolebindings"], verbs: ["deletecollection"]}] @exact()
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: "seaweedfs-operator-csi-cleanup"
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "seaweedfs-operator-csi-cleanup"}
			subjects: [{kind: "ServiceAccount", name: "seaweedfs-operator", namespace: "seaweedfs"}] @exact()
		}] @exact()
	}
}

"the clean-up grant follows a renamed operator": test.#AddonRender & {
	addon: ".."
	parameter: {csi: true, values: fullnameOverride: "swop"}
	expect: components: "csi-cleanup": properties: objects: [_, {subjects: [{name: "swop"}]}]
}

"no clean-up grant for an operator the addon didn't install": test.#AddonRender & {
	addon: ".."
	parameter: {csi: true, chartInstall: false}
	expect: components: {"crate-seaweedfs": _} @exact()
}
