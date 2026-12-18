import (
	"encoding/base64"
	"vela/test"
)

_c: {
	definition: "cluster-api/v1alpha1/cluster"
	context: {name: "dev", appName: "cluster-dev", namespace: *"vela-system" | string, appNamespace: *"vela-system" | string}
	parameter: {class: "quick-start", kubernetesVersion: *"v1.34.0" | string}
}

// --- the Cluster ---

"renders a Cluster from its class, labelled for its ClusterResourceSet": test.#ComponentRender & _c & {
	expect: output: {
		apiVersion: "cluster.x-k8s.io/v1beta2"
		kind:       "Cluster"
		metadata: {name: "dev", namespace: "capi-clusters", labels: {"cluster-api.oam.dev/register": "dev"}}
		spec: {
			paused: false
			topology: {
				classRef: {name: "quick-start", namespace?: _|_}
				version: "v1.34.0"
				controlPlane: replicas: 1
				workers?:   _|_
				variables?: _|_
			}
			clusterNetwork?: _|_
		}
	}
}

"puts the Cluster in the namespace it names, and the class's namespace on its reference": test.#ComponentRender & _c & {
	parameter: {namespace: "team-a", classNamespace: "classes"}
	expect: output: {
		metadata: namespace: "team-a"
		spec: topology: classRef: {name: "quick-start", namespace: "classes"}
	}
}

"maps node pools by name, each from a worker class": test.#ComponentRender & _c & {
	parameter: workers: [
		{name: "md-0", class: "default-worker", replicas: 2, failureDomain: "fd1", labels: tier: "web"},
		{name: "md-1", class: "default-worker", replicas: 0},
	]
	expect: output: spec: topology: workers: machineDeployments: [
		{name: "md-0", class: "default-worker", replicas: 2, failureDomain: "fd1", metadata: {labels: tier: "web", annotations?: _|_}},
		{name: "md-1", class: "default-worker", replicas: 0, metadata?: _|_},
	] @exact()
}

"an autoscaled pool carries the autoscaler's bounds and no replicas, so KubeVela leaves its size alone": test.#ComponentRender & _c & {
	parameter: workers: [{name: "md-0", class: "default-worker", autoscaling: {min: 1, max: 5}}]
	expect: output: spec: topology: workers: machineDeployments: [{
		name:      "md-0"
		replicas?: _|_
		metadata: annotations: {
			"cluster.x-k8s.io/cluster-api-autoscaler-node-group-min-size": "1"
			"cluster.x-k8s.io/cluster-api-autoscaler-node-group-max-size": "5"
		}
	}]
}

"turns variables into the class's list, values kept as written": test.#ComponentRender & _c & {
	parameter: variables: {imageRepository: "", podSecurityStandard: {enabled: false}}
	expect: output: spec: topology: variables: [
		{name: "imageRepository", value: ""},
		{name: "podSecurityStandard", value: enabled: false},
	]
}

"sets the networks it is given": test.#ComponentRender & _c & {
	parameter: network: {pods: ["192.168.0.0/16"], services: ["10.128.0.0/12"], serviceDomain: "cluster.local"}
	expect: output: spec: clusterNetwork: {
		pods: cidrBlocks: ["192.168.0.0/16"]
		services: cidrBlocks: ["10.128.0.0/12"]
		serviceDomain: "cluster.local"
	}
}

"takes three control plane machines": test.#ComponentRender & _c & {
	parameter: controlPlane: replicas: 3
	expect: output: spec: topology: controlPlane: replicas: 3
}

"refuses two control plane machines, which lose etcd's quorum with one": test.#ComponentRender & _c & {
	parameter: controlPlane: replicas: 2
	expect: error: _
}

"pauses": test.#ComponentRender & _c & {
	parameter: paused: true
	expect: output: spec: paused: true
}

// --- registration ---

"registers through a skeleton Secret with no credential in it": test.#ComponentRender & _c & {
	parameter: cluster: {labels: env: "dev", alias: "Dev"}
	expect: outputs: "cluster-secret": {
		metadata: {
			name:      "dev"
			namespace: "vela-system"
			labels: {env: "dev", "cluster.core.oam.dev/cluster-credential-type"?: _|_}
			annotations: {"cluster-api.oam.dev/owner": "capi-clusters/dev", "cluster.core.oam.dev/cluster-alias": "Dev"} @exact()
		}
		type:        "Opaque"
		data?:       _|_
		stringData?: _|_
	}
}

"registers under the cluster name it is given": test.#ComponentRender & _c & {
	parameter: cluster: name: "staging"
	expect: outputs: {
		"cluster-secret": metadata: name: "staging"
		"register-role-cluster-secret": {metadata: name: "staging-cluster-api-register", rules: [{resourceNames: ["staging"]}]}
		"register-deployment": spec: template: spec: containers: [{env: [_, {name: "CLUSTER", value: "staging"}, ...]}]
	}
}

"gives KubeVela cluster-admin on the workload cluster once, through an ApplyOnce ClusterResourceSet": test.#ComponentRender & _c & {
	expect: outputs: {
		"rbac-configmap": {
			metadata: {name: "dev-kubevela-rbac", namespace: "capi-clusters"}
			data: "kubevela.yaml": =~"kind: ClusterRoleBinding(.|\n)*name: cluster-admin(.|\n)*name: kubevela\n    namespace: kube-system"
		}
		clusterresourceset: spec: {
			clusterSelector: matchLabels: {"cluster-api.oam.dev/register": "dev"} @exact()
			resources: [{kind: "ConfigMap", name: "dev-kubevela-rbac"}] @exact()
			strategy: "ApplyOnce"
		}
	}
}

"the mover may read this cluster's kubeconfig alone, and get and patch this cluster's Secret alone": test.#ComponentRender & _c & {
	expect: outputs: {
		"register-role-kubeconfig": {
			metadata: namespace: "capi-clusters"
			rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: ["dev-kubeconfig"], verbs: ["get"]}] @exact()
		}
		"register-role-cluster-secret": {
			metadata: namespace: "vela-system"
			rules: [{apiGroups: [""], resources: ["secrets"], resourceNames: ["dev"], verbs: ["get", "patch"]}] @exact()
		}
		"register-rolebinding-cluster-secret": subjects: [{kind: "ServiceAccount", name: "dev-kubevela-register", namespace: "capi-clusters"}] @exact()
	}
}

"the mover runs restricted, keeps what it reads in memory, and mints a 1-hour token at four fifths of its life": test.#ComponentRender & _c & {
	expect: outputs: "register-deployment": spec: template: spec: {
		serviceAccountName: "dev-kubevela-register"
		securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
		containers: [{
			image: =~"^alpine/k8s:1\\.35\\.10@sha256:"
			command: ["sh", "-c", =~"create token kubevela -n kube-system --duration=\"\\$TTL\""]
			env: [_, _, _, _, _, _, {name: "TTL", value: "3600s"}, {name: "REFRESH", value: "2880"}]
			securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
			volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
		}]
		volumes: [{name: "tmp", emptyDir: medium: "Memory"}] @exact()
	}
}

"the mover never writes the kubeconfig anywhere but memory, and never into the cluster Secret": test.#ComponentRender & _c & {
	expect: outputs: "register-deployment": spec: template: spec: containers: [{
		command: ["sh", "-c", !~"(kubeconfig|/tmp/admin)[^\n]*(patch|apply|create secret)"]
	}]
}

"takes a token lifetime in hours and minutes": test.#ComponentRender & _c & {
	parameter: tokenTTL: "2h30m"
	expect: outputs: "register-deployment": spec: template: spec: containers: [{env: [_, _, _, _, _, _, {value: "9000s"}, {value: "7200"}]}]
}

"refuses a token lifetime under 10 minutes": test.#ComponentRender & _c & {
	parameter: tokenTTL: "5m"
	expect: error: =~"tokenTTL 5m is outside 10m to 24h"
}

"refuses a token lifetime over a day": test.#ComponentRender & _c & {
	parameter: tokenTTL: "25h"
	expect: error: =~"tokenTTL 25h is outside 10m to 24h"
}

"renders the Cluster alone when register is off": test.#ComponentRender & _c & {
	parameter: register: false
	expect: {
		output: metadata: labels: "cluster-api.oam.dev/register"?: _|_
		outputs: {} @exact()
	}
}

// --- refusals ---

"refuses registering from outside vela-system": test.#ComponentRender & _c & {
	context: {namespace: "team-a", appNamespace: "team-a"}
	expect: error: =~"only an Application in vela-system may write"
}

"makes a Cluster outside vela-system when register is off": test.#ComponentRender & _c & {
	context: {namespace: "team-a", appNamespace: "team-a"}
	parameter: register: false
	expect: output: kind: "Cluster"
}

"refuses registering a Cluster made on a spoke": test.#ComponentRender & _c & {
	context: cluster: "dev"
	expect: error: =~"registering a Cluster made on dev is refused"
}

"refuses the hub's own name": test.#ComponentRender & _c & {
	parameter: cluster: name: "local"
	expect: error: =~"cluster.name local is the hub's own name"
}

"refuses a Kubernetes version below KubeVela's floor": test.#ComponentRender & _c & {
	parameter: kubernetesVersion: "v1.32.4"
	expect: error: =~"kubernetesVersion v1.32.4 is older than v1.33.0"
}

"refuses a Kubernetes version that is not a tag": test.#ComponentRender & _c & {
	parameter: kubernetesVersion: "1.34"
	expect: error: _
}

"refuses a topology policy's namespace": test.#ComponentRender & _c & {
	context: namespace: "elsewhere"
	expect: error: =~"a topology policy's namespace, elsewhere"
}

"refuses a node pool listed twice": test.#ComponentRender & _c & {
	parameter: workers: [{name: "md-0", class: "default-worker"}, {name: "md-0", class: "default-worker"}]
	expect: error: =~"workers lists the pool md-0 twice"
}

"refuses replicas beside autoscaling": test.#ComponentRender & _c & {
	parameter: workers: [{name: "md-0", class: "default-worker", replicas: 2, autoscaling: {min: 1, max: 3}}]
	expect: error: =~"workers md-0 sets replicas and autoscaling"
}

"refuses autoscaling bounds the wrong way round": test.#ComponentRender & _c & {
	parameter: workers: [{name: "md-0", class: "default-worker", autoscaling: {min: 4, max: 2}}]
	expect: error: =~"min must not be more than max"
}

// --- status ---

_available: {
	spec: controlPlaneEndpoint: {host: "172.18.0.3", port: 6443}
	status: {
		phase: *"Provisioned" | string
		conditions: [{type: "Available", status: "True"}]
		controlPlane: {readyReplicas: 1, desiredReplicas: 1}
		workers: {readyReplicas: 1, desiredReplicas: 1}
	}
}
_registered: "cluster-secret": metadata: {
	labels: "cluster.core.oam.dev/cluster-credential-type": "ServiceAccountToken"
	annotations: "cluster-api.oam.dev/registered-at": "2026-12-18T19:40:00Z"
}

"provisioning, with its machine counts": test.#ComponentStatus & _c & {
	observed: output: status: {phase: "Provisioning", controlPlane: {readyReplicas: 0, desiredReplicas: 1}, workers: {readyReplicas: 0, desiredReplicas: 2}}
	expect: {healthy: false, message: "Provisioning: control plane 0 of 1 ready, workers 0 of 2"}
}

"provisioning, with what the topology can't do": test.#ComponentStatus & _c & {
	observed: output: status: conditions: [{type: "TopologyReconciled", status: "False", message: "ClusterClass quick-start not found"}]
	expect: {healthy: false, message: "Provisioning: ClusterClass quick-start not found"}
}

"available, waiting for registration, and says where to look": test.#ComponentStatus & _c & {
	observed: output: _available
	expect: {healthy: false, message: "Waiting for registration: see kubectl -n capi-clusters logs deploy/dev-kubevela-register"}
}

"available and registered": test.#ComponentStatus & _c & {
	observed: {output: _available, outputs: _registered}
	expect: {
		healthy: true
		message: "Ready, registered as dev: control plane 1 of 1 ready, workers 1 of 1"
		details: {
			phase:             "Provisioned"
			kubernetesVersion: "v1.34.0"
			class:             "quick-start"
			controlPlane:      "1/1"
			workers:           "1/1"
			endpoint:          "https://172.18.0.3:6443"
			registered:        "true"
		}
	}
}

"available, not registered when register is off": test.#ComponentStatus & _c & {
	parameter: register: false
	observed: output: _available
	expect: {healthy: true, message: "Ready: control plane 1 of 1 ready, workers 1 of 1"}
}

"deleting": test.#ComponentStatus & _c & {
	observed: {output: _available & {status: phase: "Deleting"}, outputs: _registered}
	expect: message: "Deleting: Cluster API is removing its machines"
}

"paused": test.#ComponentStatus & _c & {
	parameter: paused: true
	observed: output: _available & {spec: paused: true}
	expect: message: "Paused: Cluster API leaves it as it is until paused is off"
}

_token: "fake-token-eyJhbGciOi"

"never shows a credential from the cluster Secret": test.#ComponentStatus & _c & {
	observed: {output: _available, outputs: _registered & {"cluster-secret": data: {token: base64.Encode(null, _token), "ca.crt": base64.Encode(null, "-----BEGIN CERTIFICATE-----")}}}
	expect: {
		healthy: true
		message: !~"fake-token|ZmFrZS10b2tlb|CERTIFICATE"
		details: {
			endpoint: !~"fake-token|CERTIFICATE"
			token?:   _|_
			"ca.crt"?: _|_
		}
	}
}
