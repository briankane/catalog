import (
	"encoding/base64"
	"vela/test"
)

// Installing the chart reaches a cluster, so vela/helm is mocked, and so are the reads of the namespace and of the
// running virtual cluster.
_vc: {
	definition: "vcluster/v1alpha1/vcluster"
	context: {name: "pr-123", appName: "shop-pr-123", namespace: *"previews" | string, appNamespace: "previews"}
	_ns:     *"vcluster-pr-123" | string
	_nsLive: *true | bool
	// The StatefulSets the read of the running virtual cluster finds.
	_live: *[] | [...]
	_resources: *[
		{apiVersion: "apps/v1", kind: "StatefulSet", metadata: {name: "pr-123", namespace: _ns}},
		{apiVersion: "v1", kind: "Service", metadata: {name: "pr-123", namespace: _ns}},
		{apiVersion: "v1", kind: "Secret", metadata: {name: "vc-config-pr-123", namespace: _ns}},
		{apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: name: "vc-pr-123-v-vcluster-pr-123"},
	] | [...]
	mocks: {
		"vela/helm": "#Render": $returns: resources: _resources
		"vela/kube": "#List": [
			{$params: resource: kind: "Namespace", $returns: items: [if _nsLive {{metadata: name: _ns}}]},
			{$params: resource: kind: "StatefulSet", $returns: items: _live},
		]
	}
}

// The same virtual cluster, rendered for the spoke eu-1.
_spoke: _vc & {
	context: cluster: "eu-1"
	_ns: "vcluster-pr-123"
}

_b64: base64.Encode(null, "https://pr-123.vcluster-pr-123.svc:443")

"installs vCluster 0.38.1 from charts.loft.sh as the component, in a namespace of its own": test.#ComponentRender & _vc & {
	expect: calls: "vela/helm": "#Render": [{$params: {
		chart: {source: "vcluster", repoURL: "https://charts.loft.sh", version: "0.38.1"}
		release: {name: "pr-123", namespace: "vcluster-pr-123"}
		options: {createNamespace: false, cache: key: "shop-pr-123-pr-123"}
		context: {appName: "shop-pr-123", appNamespace: "previews", name: "pr-123", cluster: "local"}
	}}]
}

"owns the namespace, and renders the chart's objects keyed by kind and name": test.#ComponentRender & _vc & {
	expect: {
		output: {
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: name: "vcluster-pr-123"
		}
		outputs: {
			"statefulset-pr-123":                 {kind: "StatefulSet", metadata: name: "pr-123"}
			"service-pr-123":                     {kind: "Service"}
			"secret-vc-config-pr-123":            {kind: "Secret"}
			"clusterrole-vc-pr-123-v-vcluster-pr-123": {kind: "ClusterRole"}
			"cluster-secret":                     {kind: "Secret"}
			"register-role":                      {kind: "Role"}
			"register-rolebinding":               {kind: "RoleBinding"}
		} @exact()
	}
}

"asks vCluster for a token kubeconfig of its own, and signs the in-cluster name": test.#ComponentRender & _vc & {
	expect: calls: "vela/helm": "#Render": [{$params: values: {
		exportKubeConfig: additionalSecrets: [{
			name:   "vc-pr-123-kubevela"
			server: "https://pr-123.vcluster-pr-123.svc:443"
			serviceAccount: {name: "kubevela", namespace: "kube-system", clusterRole: "cluster-admin"}
		}] @exact()
		controlPlane: proxy: extraSANs: ["pr-123.vcluster-pr-123.svc"]
	}}]
}

"the register sidecar runs in the vCluster pod, hardened, pinned by digest, with a memory volume for its files": test.#ComponentRender & _vc & {
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: statefulSet: {
		sidecarContainers: [{
			name:  "kubevela-register"
			image: =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
			command: ["sh", "-c", =~"impersonate=true"]
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "CLUSTER", value: "pr-123"},
				{name: "OWNER", value: "vcluster-pr-123.pr-123"},
				{name: "NAMESPACE", value: "vcluster-pr-123"},
				{name: "SOURCE", value: "vc-pr-123-kubevela"},
				{name: "SERVICE", value: "pr-123"},
				{name: "ENDPOINT", value: "https://pr-123.vcluster-pr-123.svc:443"},
				{name: "VIA", value: ""},
				{name: "EXPOSE", value: ""},
				{name: "HOST", value: ""},
			] @exact()
			securityContext: {
				runAsNonRoot:             true
				runAsUser:                65534
				allowPrivilegeEscalation: false
				readOnlyRootFilesystem:   true
				capabilities: drop: ["ALL"]
			}
			volumeMounts: [{name: "kubevela-register", mountPath: "/tmp"}]
		}]
		persistence: addVolumes: [{name: "kubevela-register", emptyDir: medium: "Memory"}]
	}}]
}

// What KubeVela applies, and so records: the name and the endpoint, never a credential.
"the cluster Secret KubeVela renders holds the endpoint alone, and cluster-gateway ignores it until it is complete": test.#ComponentRender & _vc & {
	expect: outputs: "cluster-secret": {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      "pr-123"
			namespace: "vela-system"
			labels: {
				"cluster.core.oam.dev/cluster-credential-type"?: _|_
				"app.oam.dev/cluster"?:                          _|_
			}
			annotations: "vcluster.oam.dev/owner": "vcluster-pr-123.pr-123"
		}
		type: "Opaque"
		data: {endpoint: _b64} @exact()
	}
}

"the vCluster's own account may read and patch that one Secret, and create none": test.#ComponentRender & _vc & {
	expect: outputs: {
		"register-role": {
			kind: "Role"
			metadata: {name: "pr-123-vcluster-register", namespace: "vela-system"}
			rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: ["pr-123"], verbs: ["get", "patch"]}] @exact()
		}
		"register-rolebinding": {
			kind: "RoleBinding"
			metadata: {name: "pr-123-vcluster-register", namespace: "vela-system"}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "pr-123-vcluster-register"}
			subjects: [{kind: "ServiceAccount", name: "vc-pr-123", namespace: "vcluster-pr-123"}] @exact()
		}
	}
}

"cluster labels and an alias go on the cluster Secret": test.#ComponentRender & _vc & {
	parameter: cluster: {name: "payments", labels: {team: "payments", env: "dev"}, alias: "Payments (dev)"}
	expect: outputs: {
		"cluster-secret": metadata: {
			name: "payments"
			labels: {team: "payments", env: "dev"}
			annotations: "cluster.core.oam.dev/cluster-alias": "Payments (dev)"
		}
		"register-role": rules: [{resourceNames: ["payments"]}]
	}
}

"register off: no registration objects, sidecar or extra kubeconfig": test.#ComponentRender & _vc & {
	parameter: register: false
	expect: {
		outputs: {
			"cluster-secret"?:       _|_
			"register-role"?:        _|_
			"register-rolebinding"?: _|_
		}
		calls: "vela/helm": "#Render": [{$params: values: {
			exportKubeConfig?: _|_
			controlPlane: statefulSet: {sidecarContainers?: _|_, persistence: addVolumes?: _|_}
		}}]
	}
}

"a namespace of its own name": test.#ComponentRender & _vc & {
	_ns: "team-a-vc"
	parameter: namespace: "team-a-vc"
	expect: {
		output: metadata: name: "team-a-vc"
		calls: "vela/helm": "#Render": [{$params: {
			release: namespace: "team-a-vc"
			values: exportKubeConfig: additionalSecrets: [{server: "https://pr-123.team-a-vc.svc:443"}]
		}}]
	}
}

// Helm would make the namespace itself, which KubeVela then refuses to take over, so the first pass makes the
// namespace and the next installs into it.
"waits for its own namespace before installing": test.#ComponentRender & _vc & {
	_nsLive: false
	expect: {
		output: kind: "Namespace"
		outputs: {
			"statefulset-pr-123"?: _|_
			"cluster-secret":      _
		}
		calls: "vela/helm"?: _|_
	}
}

"an existing namespace is used, not owned": test.#ComponentRender & _vc & {
	_nsLive: false
	parameter: createNamespace: false
	expect: {
		output: {kind: "StatefulSet", metadata: name: "pr-123"}
		outputs: {
			"namespace"?:          _|_
			"statefulset-pr-123"?: _|_
		}
		calls: "vela/helm": "#Render": [{$params: options: createNamespace: false}]
	}
}

"persistence off runs the control plane as a Deployment on emptyDir": test.#ComponentRender & _vc & {
	parameter: persistence: enabled: false
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: statefulSet: persistence: volumeClaim: enabled: false}]
}

"the volume goes with the virtual cluster unless keepOnDelete": test.#ComponentRender & _vc & {
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: statefulSet: persistence: volumeClaim: {
		enabled:         true
		size:            "5Gi"
		retentionPolicy: "Delete"
		storageClass?:   _|_
	}}]
}

"keepOnDelete retains the volume, in the size and class asked": test.#ComponentRender & _vc & {
	parameter: persistence: {keepOnDelete: true, size: "20Gi", storageClass: "fast"}
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: statefulSet: persistence: volumeClaim: {
		retentionPolicy: "Retain"
		size:            "20Gi"
		storageClass:    "fast"
	}}]
}

"a Kubernetes version picks the distro's image": test.#ComponentRender & _vc & {
	parameter: kubernetesVersion: "v1.35.12"
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: distro: k8s: version: "v1.35.12"}]
}

"no Kubernetes version leaves the chart's": test.#ComponentRender & _vc & {
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: distro?: _|_}]
}

"isolation turns on the quota, the limit range, the network policy and Pod Security baseline": test.#ComponentRender & _vc & {
	parameter: isolation: true
	expect: calls: "vela/helm": "#Render": [{$params: values: policies: {
		resourceQuota: {enabled: true, quota?: _|_}
		limitRange: enabled:    true
		networkPolicy: enabled: true
		podSecurityStandard: "baseline"
	}}]
}

"no isolation leaves the chart's policies": test.#ComponentRender & _vc & {
	expect: calls: "vela/helm": "#Render": [{$params: values: policies?: _|_}]
}

"a quota caps requests and limits alike, and counts pods and services": test.#ComponentRender & _vc & {
	parameter: {isolation: true, quota: {cpu: "8", memory: "16Gi", storage: "50Gi", pods: 50, services: 10}}
	expect: calls: "vela/helm": "#Render": [{$params: values: policies: resourceQuota: quota: {
		"requests.cpu":     "8"
		"limits.cpu":       "8"
		"requests.memory":  "16Gi"
		"limits.memory":    "16Gi"
		"requests.storage": "50Gi"
		"count/pods":       50
		"count/services":   10
	} @exact()}]
}

"syncing Ingresses takes the host's classes too": test.#ComponentRender & _vc & {
	parameter: sync: ingresses: true
	expect: calls: "vela/helm": "#Render": [{$params: values: sync: {
		toHost: ingresses: enabled:        true
		fromHost: ingressClasses: enabled: true
	}}]
}

"telemetry off": test.#ComponentRender & _vc & {
	parameter: telemetry: false
	expect: calls: "vela/helm": "#Render": [{$params: values: telemetry: enabled: false}]
}

"pods settings reach the control plane": test.#ComponentRender & _vc & {
	parameter: {
		resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"}
		nodeSelector: pool: "vclusters"
		tolerations: [{key: "vclusters", operator: "Exists", effect: "NoSchedule"}]
		priorityClassName: "platform"
		imageRegistry:     "registry.example.com"
	}
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: {
		statefulSet: {
			resources: {requests: {cpu: "200m", memory: "256Mi"}, limits: memory: "1Gi"}
			scheduling: {
				nodeSelector: pool: "vclusters"
				tolerations: [{key: "vclusters", operator: "Exists", effect: "NoSchedule"}]
				priorityClassName: "platform"
			}
		}
		advanced: defaultImageRegistry: "registry.example.com"
	}}]
}

"exposed through a LoadBalancer for people, KubeVela keeps the in-cluster endpoint": test.#ComponentRender & _vc & {
	parameter: expose: type: "LoadBalancer"
	expect: {
		calls: "vela/helm": "#Render": [{$params: values: controlPlane: {
			service: spec: type: "LoadBalancer"
			ingress?: _|_
		}}]
		outputs: "cluster-secret": data: endpoint: _b64
	}
}

"exposed through a NodePort at a host, signed for it": test.#ComponentRender & _vc & {
	parameter: expose: {type: "NodePort", host: "203.0.113.10", nodePort: 31443}
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: {
		service: {spec: type: "NodePort", httpsNodePort: 31443}
		proxy: extraSANs: ["pr-123.vcluster-pr-123.svc", "203.0.113.10"]
	}}]
}

"exposed through an Ingress, passed through to the API server": test.#ComponentRender & _vc & {
	parameter: expose: {type: "Ingress", host: "pr-123.vc.example.com", ingressClassName: "nginx"}
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: {
		ingress: {enabled: true, host: "pr-123.vc.example.com", spec: ingressClassName: "nginx"}
		service?: _|_
		proxy: extraSANs: ["pr-123.vcluster-pr-123.svc", "pr-123.vc.example.com"]
	}}]
}

"a NodePort with isolation allows the one node port it needs": test.#ComponentRender & _vc & {
	parameter: {isolation: true, expose: {type: "NodePort", host: "203.0.113.10"}}
	expect: calls: "vela/helm": "#Render": [{$params: values: policies: resourceQuota: quota: "services.nodeports": 1}]
}

"values win over a designed parameter": test.#ComponentRender & _vc & {
	parameter: {telemetry: false, values: {telemetry: enabled: true, controlPlane: coredns: enabled: false}}
	expect: calls: "vela/helm": "#Render": [{$params: values: {telemetry: enabled: true, controlPlane: coredns: enabled: false}}]
}

"extra SANs, sidecars and volumes in values are added to the addon's, not swapped for them": test.#ComponentRender & _vc & {
	parameter: values: controlPlane: {
		proxy: extraSANs: ["vc.example.com"]
		statefulSet: {
			sidecarContainers: [{name: "audit", image: "example/audit:1"}]
			persistence: addVolumes: [{name: "audit", emptyDir: {}}]
		}
	}
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: {
		proxy: extraSANs: ["pr-123.vcluster-pr-123.svc", "vc.example.com"]
		statefulSet: {
			sidecarContainers: [{name: "kubevela-register"}, {name: "audit"}]
			persistence: addVolumes: [{name: "kubevela-register"}, {name: "audit"}]
		}
	}}]
}

// --- refusals ---

"refuses the cluster name local, which is the hub": test.#ComponentRender & _vc & {
	parameter: cluster: name: "local"
	expect: error: =~"cluster.name local is the hub's own name"
}

"refuses a Kubernetes version below KubeVela's floor": test.#ComponentRender & _vc & {
	parameter: kubernetesVersion: "v1.32.4"
	expect: error: =~"kubernetesVersion v1.32.4 is older than v1.33"
}

"refuses a Kubernetes version that is not a tag": test.#ComponentRender & _vc & {
	parameter: kubernetesVersion: "1.35"
	expect: error: _
}

"refuses going back to an older Kubernetes version than the virtual cluster runs": test.#ComponentRender & _vc & {
	parameter: kubernetesVersion: "v1.35.12"
	_live: [{spec: template: spec: initContainers: [
		{name: "vcluster", image: "ghcr.io/loft-sh/vcluster-pro:0.38.1"},
		{name: "kubernetes", image: "ghcr.io/loft-sh/kubernetes:v1.36.8"},
	]}]
	expect: error: =~"kubernetesVersion v1.35.12 is older than v1.36.8, which the virtual cluster runs"
}

"allows the same or a newer Kubernetes version than the virtual cluster runs": test.#ComponentRender & _vc & {
	parameter: kubernetesVersion: "v1.36.9"
	_live: [{spec: template: spec: initContainers: [{name: "kubernetes", image: "ghcr.io/loft-sh/kubernetes:v1.36.8-full"}]}]
	expect: calls: "vela/helm": "#Render": [{$params: values: controlPlane: distro: k8s: version: "v1.36.9"}]
}

"refuses exportKubeConfig in values, which registration owns": test.#ComponentRender & _vc & {
	parameter: values: exportKubeConfig: additionalSecrets: [{name: "x", namespace: "vela-system"}]
	expect: error: =~"values.exportKubeConfig is the addon's"
}

"refuses a database data source in values, which would be recorded": test.#ComponentRender & _vc & {
	parameter: values: controlPlane: backingStore: database: external: {enabled: true, dataSource: "mysql://root:hunter2@db:3306/vc"}
	expect: error: =~"values.controlPlane.backingStore.database.external.dataSource"
}

"refuses a chart version outside one minor": test.#ComponentRender & _vc & {
	parameter: version: ">=0.37.0"
	expect: error: =~"version >=0.37.0 is not a vCluster chart version or a range within one minor"
}

"refuses a chart version older than 0.37": test.#ComponentRender & _vc & {
	parameter: version: "0.36.2"
	expect: error: =~"version 0.36.2 is older than 0.37.0"
}

"takes a range within one minor": test.#ComponentRender & _vc & {
	parameter: version: "~0.38.0"
	expect: calls: "vela/helm": "#Render": [{$params: chart: version: "~0.38.0"}]
}

"refuses a topology namespace, which would move the cluster Secret out of vela-system": test.#ComponentRender & _vc & {
	context: namespace: "shop"
	expect: error: =~"a topology policy's namespace"
}

"refuses a quota without isolation": test.#ComponentRender & _vc & {
	parameter: quota: pods: 5
	expect: error: =~"quota needs isolation"
}

"refuses an Ingress without a host": test.#ComponentRender & _vc & {
	parameter: expose: type: "Ingress"
	expect: error: =~"expose.host"
}

// --- a virtual cluster on a spoke ---

"refuses registering a spoke's virtual cluster that the hub can't reach": test.#ComponentRender & _spoke & {
	expect: error: =~"needs expose"
}

"refuses registering a spoke's virtual cluster on a NodePort without the node's address": test.#ComponentRender & _spoke & {
	parameter: expose: type: "NodePort"
	expect: error: =~"expose.host"
}

"a spoke's virtual cluster unregistered needs no exposure": test.#ComponentRender & _spoke & {
	parameter: register: false
	expect: {
		outputs: {"cluster-secret"?: _|_, "register-deployment"?: _|_}
		calls: "vela/helm": "#Render": [{$params: context: cluster: "eu-1"}]
	}
}

"a spoke's virtual cluster at a known host: endpoint and SANs from it, no sidecar": test.#ComponentRender & _spoke & {
	parameter: expose: {type: "LoadBalancer", host: "vc.eu-1.example.com"}
	expect: {
		calls: "vela/helm": "#Render": [{$params: values: {
			exportKubeConfig: additionalSecrets: [{name: "vc-pr-123-kubevela", server: "https://vc.eu-1.example.com"}]
			controlPlane: {
				service: spec: type: "LoadBalancer"
				proxy: extraSANs: ["pr-123.vcluster-pr-123.svc", "vc.eu-1.example.com"]
				statefulSet: {sidecarContainers?: _|_, persistence: addVolumes?: _|_}
			}
		}}]
		outputs: "cluster-secret": data: {endpoint: base64.Encode(null, "https://vc.eu-1.example.com")} @exact()
	}
}

"a spoke's LoadBalancer address is read by the mover, so the cluster Secret starts without an endpoint": test.#ComponentRender & _spoke & {
	parameter: expose: type: "LoadBalancer"
	expect: outputs: {
		"cluster-secret": {metadata: labels: "app.oam.dev/cluster": "local", data?: _|_}
		"register-deployment": spec: template: spec: containers: [{env: [
			{name: "HOME", value: "/tmp"},
			{name: "CLUSTER", value: "pr-123"},
			{name: "OWNER", value: "vcluster-pr-123.pr-123"},
			{name: "NAMESPACE", value: "vcluster-pr-123"},
			{name: "SOURCE", value: "vc-pr-123-kubevela"},
			{name: "SERVICE", value: "pr-123"},
			{name: "ENDPOINT", value: ""},
			{name: "VIA", value: "eu-1"},
			{name: "EXPOSE", value: "LoadBalancer"},
			{name: "HOST", value: ""},
		]}]
	}
}

"a spoke's virtual cluster is registered by a mover on the hub, reading through cluster-gateway as itself": test.#ComponentRender & _spoke & {
	parameter: expose: {type: "NodePort", host: "172.18.0.5"}
	expect: outputs: {
		"register-serviceaccount": {
			kind: "ServiceAccount"
			metadata: {name: "vc-pr-123-register", namespace: "vela-system", labels: "app.oam.dev/cluster": "local"}
		}
		"register-role": {
			metadata: {namespace: "vela-system", labels: "app.oam.dev/cluster": "local"}
			rules: [{resources: ["secrets"], resourceNames: ["pr-123"], verbs: ["get", "patch"]}] @exact()
		}
		"register-rolebinding": {
			metadata: labels: "app.oam.dev/cluster": "local"
			subjects: [{kind: "ServiceAccount", name: "vc-pr-123-register", namespace: "vela-system"}] @exact()
		}
		// Through the gateway only to eu-1, and only reads.
		"register-clusterrole": {
			kind: "ClusterRole"
			metadata: {name: "vcluster-register-pr-123", labels: "app.oam.dev/cluster": "local"}
			rules: [{apiGroups: ["cluster.core.oam.dev"], resources: ["clustergateways/proxy"], resourceNames: ["eu-1"], verbs: ["get"]}] @exact()
		}
		"register-clusterrolebinding": {
			metadata: labels: "app.oam.dev/cluster": "local"
			roleRef: {kind: "ClusterRole", name: "vcluster-register-pr-123"}
			subjects: [{kind: "ServiceAccount", name: "vc-pr-123-register", namespace: "vela-system"}] @exact()
		}
		// On the spoke, what the mover reads as itself.
		"register-reader-role": {
			kind: "Role"
			metadata: {name: "vc-pr-123-register", namespace: "vcluster-pr-123", labels: "app.oam.dev/cluster"?: _|_}
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: ["vc-pr-123-kubevela"], verbs: ["get"]},
				{apiGroups: [""], resources: ["services"], resourceNames: ["pr-123"], verbs: ["get"]},
			] @exact()
		}
		"register-reader-rolebinding": {
			metadata: namespace: "vcluster-pr-123"
			subjects: [{kind: "ServiceAccount", name: "vc-pr-123-register", namespace: "vela-system"}] @exact()
		}
		"register-deployment": {
			kind: "Deployment"
			metadata: {name: "vc-pr-123-register", namespace: "vela-system", labels: "app.oam.dev/cluster": "local"}
			spec: template: spec: {
				serviceAccountName: "vc-pr-123-register"
				securityContext: {runAsNonRoot: true, seccompProfile: type: "RuntimeDefault"}
				containers: [{
					name:  "register"
					image: =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
					env: [_, _, _, _, _, _, {name: "ENDPOINT", value: ""}, {name: "VIA", value: "eu-1"}, {name: "EXPOSE", value: "NodePort"}, {name: "HOST", value: "172.18.0.5"}]
					securityContext: {readOnlyRootFilesystem: true, allowPrivilegeEscalation: false}
				}]
				volumes: [{name: "tmp", emptyDir: medium: "Memory"}]
			}
		}
		"register-rolebinding"?: _
	}
}

// --- status ---

_ready: {
	"statefulset-pr-123": {spec: replicas: 1, metadata: generation: 2, status: {replicas: 1, readyReplicas: 1, updatedReplicas: 1, observedGeneration: 2}}
}
_registered: "cluster-secret": metadata: {
	labels: "cluster.core.oam.dev/cluster-credential-type": "ServiceAccountToken"
	annotations: "vcluster.oam.dev/registered-at": "2026-12-17T10:00:00Z"
}
_token: "eyJhbGciOiJSUzI1NiJ9.fake-token-for-the-test"

"starting while the control plane isn't ready": test.#ComponentStatus & _vc & {
	observed: outputs: "statefulset-pr-123": status: {replicas: 1, readyReplicas: 0}
	expect: {healthy: false, message: "Starting"}
}

"ready, waiting for registration, and says where to look": test.#ComponentStatus & _vc & {
	observed: outputs: _ready
	expect: {
		healthy: false
		message: "Waiting for registration (kubectl logs -n vcluster-pr-123 -l app=vcluster,release=pr-123 -c kubevela-register)"
	}
}

"ready and registered": test.#ComponentStatus & _vc & {
	observed: outputs: _ready & _registered
	expect: {
		healthy: true
		message: "Ready"
		details: {
			cluster:   "pr-123"
			endpoint:  "https://pr-123.vcluster-pr-123.svc:443"
			namespace: "vcluster-pr-123"
			chartVersion: "0.38.1"
			connect:   "vcluster connect pr-123 -n vcluster-pr-123"
		}
	}
}

"ready, not registered when register is off": test.#ComponentStatus & _vc & {
	parameter: register: false
	observed: outputs: _ready
	expect: {healthy: true, message: "Ready, not registered", details: cluster?: _|_}
}

"a Deployment control plane is ready by its own counts": test.#ComponentStatus & _vc & {
	parameter: {register: false, persistence: enabled: false}
	_resources: [{apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "pr-123", namespace: "vcluster-pr-123"}}]
	observed: outputs: "deployment-pr-123": {spec: replicas: 1, metadata: generation: 1, status: {replicas: 1, readyReplicas: 1, updatedReplicas: 1, observedGeneration: 1}}
	expect: {healthy: true, message: "Ready, not registered"}
}

"never shows a credential from the cluster Secret": test.#ComponentStatus & _vc & {
	observed: outputs: _ready & _registered & {"cluster-secret": data: {token: base64.Encode(null, _token), "ca.crt": base64.Encode(null, "-----BEGIN CERTIFICATE-----")}}
	expect: {
		healthy: true
		message: !~"fake-token|ZmFrZS10b2tlb|CERTIFICATE"
		details: {
			cluster:  !~"fake-token|CERTIFICATE"
			endpoint: !~"fake-token|CERTIFICATE"
			token?:   _|_
			"ca.crt"?: _|_
		}
	}
}

"a spoke's discovered endpoint shows once the mover has written it": test.#ComponentStatus & _spoke & {
	parameter: expose: type: "LoadBalancer"
	observed: outputs: _ready & _registered & {"cluster-secret": metadata: annotations: "vcluster.oam.dev/endpoint": "https://172.18.0.9"}
	expect: {healthy: true, details: endpoint: "https://172.18.0.9"}
}

"a spoke's registration wait points at the mover on the hub": test.#ComponentStatus & _spoke & {
	parameter: expose: type: "LoadBalancer"
	observed: outputs: _ready
	expect: {healthy: false, message: "Waiting for registration (kubectl logs -n vela-system deploy/vc-pr-123-register)"}
}

"a spoke's virtual cluster behind an Ingress is registered at the Ingress's host": test.#ComponentRender & _spoke & {
	parameter: expose: {type: "Ingress", host: "pr-123.eu-1.example.com"}
	expect: outputs: {
		"cluster-secret": data: endpoint: base64.Encode(null, "https://pr-123.eu-1.example.com")
		"register-deployment": spec: template: spec: containers: [{env: [_, _, _, _, _, _, {name: "ENDPOINT", value: "https://pr-123.eu-1.example.com"}, _, _, _]}]
	}
}

"a spoke's virtual cluster on a known node port is registered at it": test.#ComponentRender & _spoke & {
	parameter: expose: {type: "NodePort", host: "172.18.0.5", nodePort: 31443}
	expect: outputs: "cluster-secret": data: endpoint: base64.Encode(null, "https://172.18.0.5:31443")
}

"a spoke's NodePort that Kubernetes picks is read by the mover": test.#ComponentRender & _spoke & {
	parameter: expose: {type: "NodePort", host: "172.18.0.5"}
	expect: outputs: "cluster-secret": data?: _|_
}
