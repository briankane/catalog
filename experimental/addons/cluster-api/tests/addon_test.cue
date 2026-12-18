import "vela/test"

_a: addon: ".."

"installs the operator chart, the namespaces, core and kubeadm, and nothing else by default": test.#AddonRender & _a & {
	expect: {
		components: {
			"cluster-api-operator": properties: {
				chart: {source: "cluster-api-operator", repoURL: "https://kubernetes-sigs.github.io/cluster-api-operator", version: "0.30.1"}
				release: {name: "cluster-api-operator", namespace: "capi-operator-system"}
			}
			"cluster-api-namespaces": properties: objects: [
				{kind: "Namespace", metadata: name: "capi-clusters"},
				{metadata: name: "capi-system"},
				{metadata: name: "capi-kubeadm-bootstrap-system"},
				{metadata: name: "capi-kubeadm-control-plane-system"},
			] @exact()
			"provider-core": properties: {
				objects: [{
					apiVersion: "operator.cluster.x-k8s.io/v1alpha2"
					kind:       "CoreProvider"
					metadata: {name: "cluster-api", namespace: "capi-system"}
					spec: {
						version: "v1.14.5"
						manager: featureGates: {ClusterTopology: true} @exact()
						deployment: {replicas: 1, containers?: _|_, nodeSelector?: _|_}
						configSecret?: _|_
						fetchConfig?:  _|_
					}
				}, {
					kind: "ConfigMap"
					metadata: {name: "cluster-api-addon-provider-core", namespace: "capi-system"}
					data: {provider: "CoreProvider/cluster-api", version: "v1.14.5"}
				}] @exact()
				kstatus: {enabled: true, strict: true}
			}
			"provider-bootstrap-kubeadm": properties: objects: [{kind: "BootstrapProvider", metadata: name: "kubeadm", spec: {version: "v1.14.5", manager?: _|_}}, ...]
			"provider-control-plane-kubeadm": properties: objects: [{kind: "ControlPlaneProvider", metadata: {name: "kubeadm", namespace: "capi-kubeadm-control-plane-system"}, spec: manager: featureGates: ClusterTopology: true}, ...]
			"provider-infrastructure-docker"?: _|_
			"provider-infrastructure-aws"?:    _|_
			"provider-bootstrap-k3s"?:         _|_
			"crate-cluster-api": _
		}
	}
}

"keeps the providers and every namespace when disabled, by default, and lets the operator go": test.#AddonRender & _a & {
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "cluster-api-keep"
		properties: {
			order: "dependency"
			rules: [{
				selector: {componentNames: ["cluster-api-namespaces"], resourceTypes: ["Namespace"], resourceNames: ["capi-clusters"]}
				strategy: "never"
			}, {
				selector: {
					componentNames: ["cluster-api-namespaces", "provider-core", "provider-bootstrap-kubeadm", "provider-control-plane-kubeadm"]
					resourceTypes: ["Namespace", "CoreProvider", "BootstrapProvider", "ControlPlaneProvider", "InfrastructureProvider", "AddonProvider", "IPAMProvider", "RuntimeExtensionProvider"]
				}
				strategy: "never"
			}] @exact()
		}
	}] @contains()
}

"removes the providers and the operator on disable when asked, never the Clusters' namespace": test.#AddonRender & _a & {
	parameter: removeProvidersOnDisable: true
	expect: application: spec: policies: [{
		name: "cluster-api-keep"
		properties: rules: [{selector: resourceNames: ["capi-clusters"], strategy: "never"}] @exact()
	}] @contains()
}

"takes back the providers and namespaces an earlier disable kept, whatever this one removes": test.#AddonRender & _a & {
	parameter: removeProvidersOnDisable: true
	expect: application: spec: policies: [{
		type: "take-over"
		name: "cluster-api-take-over"
		properties: rules: [{
			selector: {
				componentNames: ["cluster-api-namespaces", "provider-core", "provider-bootstrap-kubeadm", "provider-control-plane-kubeadm"]
				resourceTypes: ["Namespace", "CoreProvider", "BootstrapProvider", "ControlPlaneProvider", "InfrastructureProvider", "AddonProvider", "IPAMProvider", "RuntimeExtensionProvider"]
			}
		}] @exact()
	}] @contains()
}

"deploys the providers with the operator, each waiting on it, then waits for them to be Ready": test.#AddonRender & _a & {
	expect: components: "provider-bootstrap-kubeadm": dependsOn: ["cluster-api-operator", "cluster-api-namespaces"]
	expect: application: spec: workflow: steps: [
		{name: "install-owners"},
		{name: "guard"},
		{name: "guard-clean-up"},
		{name: "deploy", properties: policies: ["deploy-cluster-api", "cluster-api-install"]},
		{name: "verify", properties: policies: ["deploy-cluster-api", "cluster-api-operator-verify"]},
		{name: "verify-clean-up"},
		{name: "crate-cluster-api"},
	] @exact()
}

"stays on the hub": test.#AddonRender & _a & {
	parameter: {}
	expect: application: spec: policies: [{type: "topology", name: "deploy-cluster-api", properties: clusters: ["local"]}] @contains()
}

"turns on the Docker provider, with ClusterTopology": test.#AddonRender & _a & {
	parameter: infrastructure: docker: true
	expect: components: "provider-infrastructure-docker": properties: objects: [{
		kind: "InfrastructureProvider"
		metadata: {name: "docker", namespace: "capd-system"}
		spec: {version: "v1.14.5", manager: featureGates: ClusterTopology: true}
	}, ...]
}

"turns on the cloud providers at their own versions, each reading its settings Secret from vela-system, with no gate their manifests lack": test.#AddonRender & _a & {
	parameter: infrastructure: {
		aws: {enabled: true, configSecret: "capa-credentials"}
		azure: {enabled: true, version: "v1.28.2"}
		gcp: {enabled: true, configSecret: "capg-credentials"}
	}
	expect: components: {
		"provider-infrastructure-aws": properties: objects: [{metadata: {name: "aws", namespace: "capa-system"}, spec: {version: "v2.13.1", configSecret: {name: "capa-credentials", namespace: "vela-system"}, manager?: _|_}}, ...]
		"provider-infrastructure-azure": properties: objects: [{metadata: {name: "azure", namespace: "capz-system"}, spec: {version: "v1.28.2", configSecret?: _|_}}, ...]
		"provider-infrastructure-gcp": properties: objects: [{metadata: {name: "gcp", namespace: "capg-system"}, spec: configSecret: name: "capg-credentials"}, ...]
		"cluster-api-namespaces": properties: objects: [_, _, _, _, {metadata: name: "capa-system"}, {metadata: name: "capz-system"}, {metadata: name: "capg-system"}] @exact()
	}
}

"turns on k3s, and off kubeadm": test.#AddonRender & _a & {
	parameter: bootstrap: {kubeadm: false, k3s: enabled: true}
	expect: components: {
		"provider-bootstrap-k3s": properties: objects: [{kind: "BootstrapProvider", metadata: {name: "k3s", namespace: "capi-k3s-bootstrap-system"}, spec: version: "v0.5.1"}, ...]
		"provider-control-plane-k3s": properties: objects: [{kind: "ControlPlaneProvider", metadata: {name: "k3s", namespace: "capi-k3s-control-plane-system"}, spec: manager?: _|_}, ...]
		"provider-bootstrap-kubeadm"?:     _|_
		"provider-control-plane-kubeadm"?: _|_
	}
}

"adds more providers by type and name, with a fetch URL for one clusterctl doesn't know": test.#AddonRender & _a & {
	parameter: extraProviders: [
		{type: "infrastructure", name: "vsphere", version: "v1.15.0"},
		{type: "ipam", name: "in-cluster", version: "v1.1.0", namespace: "ipam-system", fetchURL: "https://github.com/kubernetes-sigs/cluster-api-ipam-provider-in-cluster/releases/v1.1.0/ipam-components.yaml"},
	]
	expect: components: {
		"provider-infrastructure-vsphere": properties: objects: [{kind: "InfrastructureProvider", metadata: {name: "vsphere", namespace: "vsphere-system"}, spec: {version: "v1.15.0", fetchConfig?: _|_}}, ...]
		"provider-ipam-in-cluster": properties: objects: [{kind: "IPAMProvider", metadata: {name: "in-cluster", namespace: "ipam-system"}, spec: fetchConfig: url: "https://github.com/kubernetes-sigs/cluster-api-ipam-provider-in-cluster/releases/v1.1.0/ipam-components.yaml"}, ...]
	}
}

"refuses a provider listed twice": test.#AddonRender & _a & {
	parameter: extraProviders: [{name: "vsphere", version: "v1.15.0"}, {name: "vsphere", version: "v1.15.1"}]
	expect: error: =~"extraProviders lists the infrastructure provider vsphere twice"
}

"sets feature gates on the core provider, ClusterTopology always on": test.#AddonRender & _a & {
	parameter: featureGates: {MachinePool: false, ClusterTopology: false, InPlaceUpdates: true}
	expect: components: "provider-core": properties: objects: [{spec: manager: featureGates: {MachinePool: false, InPlaceUpdates: true, ClusterTopology: true} @exact()}, ...]
}

"fetches with a GitHub token, unless a provider has a settings Secret of its own": test.#AddonRender & _a & {
	parameter: {githubTokenSecret: "capi-github-token", infrastructure: aws: {enabled: true, configSecret: "capa-credentials"}}
	expect: components: {
		"provider-core": properties: objects: [{spec: configSecret: {name: "capi-github-token", namespace: "vela-system"}}, ...]
		"provider-infrastructure-aws": properties: objects: [{spec: configSecret: name: "capa-credentials"}, ...]
	}
}

"fetches from a mirror by provider name": test.#AddonRender & _a & {
	parameter: providerMirrors: {"cluster-api": url: "https://mirror.example.com/cluster-api/releases", kubeadm: oci: "registry.example.com/capi/kubeadm:v1.14.5"}
	expect: components: {
		"provider-core": properties: objects: [{spec: fetchConfig: {url: "https://mirror.example.com/cluster-api/releases"} @exact()}, ...]
		"provider-bootstrap-kubeadm": properties: objects: [{spec: fetchConfig: oci: "registry.example.com/capi/kubeadm:v1.14.5"}, ...]
	}
}

"puts every controller's pods where the Pods parameters say, the operator's too": test.#AddonRender & _a & {
	parameter: {
		replicas: 2
		resources: requests: {cpu: "50m", memory: "64Mi"}
		nodeSelector: pool: "system"
		tolerations: [{key: "dedicated", operator: "Equal", value: "system", effect: "NoSchedule"}]
		imageRegistry: "registry.example.com/"
	}
	expect: components: {
		"cluster-api-operator": properties: values: {
			replicaCount: 2
			resources: manager: requests: {cpu: "50m", memory: "64Mi"}
			nodeSelector: pool: "system"
			tolerations: [{key: "dedicated"}]
			image: manager: repository: "registry.example.com/capi-operator/cluster-api-operator"
		}
		"provider-core": properties: objects: [{spec: deployment: {
			replicas: 2
			nodeSelector: pool: "system"
			tolerations: [{key: "dedicated"}]
			containers: [{name: "manager", imageUrl: "registry.example.com/cluster-api/cluster-api-controller:v1.14.5", resources: requests: cpu: "50m"}] @exact()
		}}, ...]
	}
}

"a value in values wins over the Pods parameter it overlaps": test.#AddonRender & _a & {
	parameter: {replicas: 2, values: replicaCount: 3}
	expect: components: "cluster-api-operator": properties: values: replicaCount: 3
}

"refuses a Cluster API version outside v1.14": test.#AddonRender & _a & {
	parameter: capiVersion: "v1.15.0"
	expect: error: =~"capiVersion v1.15.0 is not a v1.14 release"
}

"refuses an operator chart older than 0.30": test.#AddonRender & _a & {
	parameter: version: "0.29.0"
	expect: error: _
}

"with chartInstall off, installs nothing but the Clusters' namespace and the crate": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: {
		components: {
			"cluster-api-namespaces": properties: objects: [{metadata: name: "capi-clusters"}] @exact()
			"cluster-api-operator"?: _|_
			"provider-core"?:        _|_
		}
	}
}

"installs with Flux": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: plan: scenarios: {flux: true, operator: true}
}

"needs cert-manager whenever it installs Cluster API": test.#AddonRender & _a & {
	expect: plan: dependencies: [{name: "cert-manager", version: ">=3.0.0"}]
}

// The upgrade rules compare capiVersion, a parameter, which #AddonRender doesn't apply: they are proven on a cluster.
"records capiVersion as the version upgrades move": test.#AddonRender & _a & {
	parameter: capiVersion: "v1.14.4"
	expect: plan: upgradeVersion: "1.14.4"
}

"fetches k3s from its releases, which the operator doesn't know by name": test.#AddonRender & _a & {
	parameter: bootstrap: k3s: enabled: true
	expect: components: {
		"provider-bootstrap-k3s": properties: objects: [{spec: fetchConfig: {url: "https://github.com/k3s-io/cluster-api-k3s/releases/v0.5.1/bootstrap-components.yaml"} @exact()}, ...]
		"provider-control-plane-k3s": properties: objects: [{spec: fetchConfig: url: "https://github.com/k3s-io/cluster-api-k3s/releases/v0.5.1/control-plane-components.yaml"}, ...]
	}
}
