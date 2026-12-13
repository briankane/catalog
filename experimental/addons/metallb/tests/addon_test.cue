import "vela/test"

_repo: "https://metallb.github.io/metallb"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// metallb/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-metallb"
	spec: components: [{
		properties: objects: [
			for k, names in {
				ComponentDefinition: ["address-pool", "bgp-peer"]
				TraitDefinition: ["load-balancer"]
			} for n in names {
				kind: k
				metadata: name: "metallb-v1alpha1-\(n)"
				spec: {crate: "metallb", apiVersion: "v1alpha1"}
			},
		] @contains()
	}]
}]

_metallbCRDs: ["bfdprofiles", "bgpadvertisements", "bgppeers", "communities", "configurationstates", "ipaddresspools", "l2advertisements", "servicebgpstatuses", "servicel2statuses"]
_frrCRDs: ["bgpsessionstates", "frrconfigurations", "frrk8sconfigurations", "frrnodestates"]

_deploy: {name: "deploy-metallb", type: "deploy", properties: policies: ["metallb-components", "metallb"]}
_crates: {name: "crate-metallb", type: "apply-component"}

"installs MetalLB 0.16.2 into metallb-system on every cluster, with FRR-K8s for BGP": test.#AddonRender & {
	addon: ".."
	expect: {
		components: metallb: {
			type: "helmchart"
			properties: {
				chart: {source: "metallb", repoURL: _repo, version: "0.16.2"}
				release: {name: "metallb", namespace: "metallb-system"}
				healthStatus: [{resource: {kind: "Deployment", name: "metallb-controller"}, condition: type: "Available"}]
				options?: _|_
				values: {
					crds: enabled: true
					frrk8s: enabled: true
					controller: {
						logLevel: "info"
						image?:             _|_
						resources?:         _|_
						nodeSelector?:      _|_
						affinity?:          _|_
						tolerations?:       _|_
						priorityClassName?: _|_
					}
					speaker: {
						logLevel: "info"
						frr: {enabled: false} @exact()
						image?:             _|_
						resources?:         _|_
						tolerations?:       _|_
						priorityClassName?: _|_
					}
					prometheus: {
						serviceMonitor: {enabled: false} @exact()
						prometheusRule: {enabled: false} @exact()
					} @exact()
					"frr-k8s": {prometheus: serviceMonitor: enabled: false} @exact()
					loadBalancerClass?: _|_
					imagePullSecrets?:  _|_
				}
			}
		}
		components: "crate-metallb": _crateDefs
		application: spec: {
			policies: [
				{type: "topology", name: "metallb", properties: {clusterLabelSelector: {}} @exact()},
				{type: "override", name: "metallb-components", properties: selector: ["metallb"]},
				{type: "garbage-collect", name: "metallb-keep-crds", properties: rules: [{
					selector: {componentNames: ["metallb"], resourceTypes: ["CustomResourceDefinition"]}
					strategy: "never"
				}]},
			] @contains()
			workflow: steps: [
				{
					name: "install-owners"
					type: "metallb-install-check"
					properties: crdNames: [for p in _metallbCRDs {"\(p).metallb.io"}, for p in _frrCRDs {"\(p).frrk8s.metallb.io"}]
				},
				_deploy,
				_crates,
			] @exact()
		}
	}
}

"chartInstall false ships the definitions alone, for a MetalLB already running": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-metallb": _crateDefs
		components: metallb?:        _|_
		application: spec: workflow: steps: [{name: "install-owners"}] @contains() @not()
	}
}

"flux: a HelmRelease keeping the CRDs, waited for, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: metallb: {
			type: "k8s-objects"
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: _repo
			}, {
				kind: "HelmRelease"
				metadata: name: "metallb"
				spec: {
					releaseName:     "metallb"
					targetNamespace: "metallb-system"
					chart: spec: {chart: "metallb", version: "0.16.2"}
					values: speaker: frr: enabled: false
					postRenderers: [{kustomize: patches: [{target: kind: "CustomResourceDefinition"}]}]
				}
			}] @exact()
		}
		application: spec: workflow: steps: [
			{name: "install-owners"},
			_deploy,
			{name: "install-ready", type: "metallb-install-check", properties: {installWith: "flux", policies: ["metallb"]}},
			_crates,
		] @exact()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

// What the controller writes after the chart applies: the CA in both webhook configurations and the conversion
// webhook, and the two webhook certificates.
_ignored: [
	{group: "admissionregistration.k8s.io", kind: "ValidatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
	{group: "apiextensions.k8s.io", kind: "CustomResourceDefinition", name: "bgppeers.metallb.io", jqPathExpressions: [".spec.conversion.webhook.clientConfig.caBundle"]},
	{kind: "Secret", name: "metallb-webhook-cert", jsonPointers: ["/data"]},
	{kind: "Secret", name: "frr-k8s-webhook-server-cert", jsonPointers: ["/data"]},
]

"argo: an Argo CD Application that leaves what the controller writes, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: metallb: properties: objects: [{
			kind: "Application"
			metadata: name: "metallb"
			spec: {
				source: {repoURL: _repo, chart: "metallb", targetRevision: "0.16.2", helm: {releaseName: "metallb", values: =~"frrk8s:\n  enabled: true"}}
				destination: namespace: "metallb-system"
				ignoreDifferences: _ignored @exact()
				syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true", "RespectIgnoreDifferences=true"]
			}
		}] @exact()
		application: spec: workflow: steps: [
			{name: "install-owners"},
			_deploy,
			{name: "install-ready", properties: installWith: "argo"},
			_crates,
		] @exact()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"a range within the 0.16 minor": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.16.0"
	expect: components: metallb: properties: chart: version: "~0.16.0"
}

"refuses a chart older than 0.16.0, the first with FRR-K8s as its BGP switch": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.15.3"
	expect: error:      =~"version 0\\.15\\.3 is older than 0\\.16\\.0"
}

"refuses a range across 0.x minors": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.16.0 <0.18.0"
	expect: error:      =~"spans more than one 0\\.x minor"
}

"bgpBackend native drops FRR-K8s and its four CRDs": test.#AddonRender & {
	addon: ".."
	parameter: bgpBackend: "native"
	expect: {
		components: metallb: properties: values: {
			frrk8s: enabled: false
			speaker: frr: enabled: false
			"frr-k8s"?: _|_
		}
		application: spec: workflow: steps: [{name: "install-owners", properties: crdNames: [for p in _metallbCRDs {"\(p).metallb.io"}]}, _, _]
	}
}

"argo on native leaves FRR-K8s's certificate out of the diff rules": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", bgpBackend: "native"}
	expect: components: metallb: properties: objects: [{spec: ignoreDifferences: [_ignored[0], _ignored[1], _ignored[2]] @exact()}]
}

"refuses a BGP backend MetalLB doesn't have": test.#AddonRender & {
	addon: ".."
	parameter: bgpBackend: "frr"
	expect: error:      =~"bgpBackend"
}

"loadBalancerClass reaches the controller and the speaker": test.#AddonRender & {
	addon: ".."
	parameter: loadBalancerClass: "metallb.io/metallb"
	expect: components: metallb: properties: values: loadBalancerClass: "metallb.io/metallb"
}

"refuses a load balancer class Kubernetes can't hold": test.#AddonRender & {
	addon: ".."
	parameter: loadBalancerClass: "metal lb"
	expect: error:      =~"loadBalancerClass"
}

"logLevel reaches the controller and the speaker": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "debug"
	expect: components: metallb: properties: values: {controller: logLevel: "debug", speaker: logLevel: "debug"}
}

"monitoring: ServiceMonitors and alerts for MetalLB and FRR-K8s, without naming Prometheus's account": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: metallb: properties: values: {
		prometheus: {
			serviceMonitor: enabled: true
			prometheusRule: enabled: true
			rbacPrometheus: false
		}
		"frr-k8s": prometheus: serviceMonitor: enabled: true
	}
}

"monitoring on native: MetalLB's alone": test.#AddonRender & {
	addon: ".."
	parameter: {monitoring: true, bgpBackend: "native"}
	expect: components: metallb: properties: values: {
		prometheus: serviceMonitor: enabled: true
		"frr-k8s"?: _|_
	}
}

_resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"}

"resources reach the controller and the speaker": test.#AddonRender & {
	addon: ".."
	parameter: resources: _resources
	expect: components: metallb: properties: values: {controller: resources: _resources, speaker: resources: _resources}
}

_tolerations: [{key: "edge", operator: "Exists", effect: "NoSchedule"}]
_affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/os", operator: "In", values: ["linux"]}]}]

"nodeSelector and affinity place the controller alone; tolerations and priority reach every pod": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: role: "infra"
		affinity:          _affinity
		tolerations:       _tolerations
		priorityClassName: "system-cluster-critical"
	}
	expect: components: metallb: properties: values: {
		controller: {nodeSelector: role: "infra", affinity: _affinity, tolerations: _tolerations, priorityClassName: "system-cluster-critical"}
		speaker: {
			tolerations:       _tolerations
			priorityClassName: "system-cluster-critical"
			nodeSelector?:     _|_
			affinity?:         _|_
		}
		"frr-k8s": frrk8s: {tolerations: _tolerations, priorityClassName: "system-cluster-critical", nodeSelector?: _|_}
	}
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "x"}]
	expect: error: =~"topologyKey"
}

"imageRegistry moves all four images under the mirror; pull secrets reach every pod": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror"]}
	expect: components: metallb: properties: values: {
		imagePullSecrets: [{name: "mirror"}]
		controller: image: repository: "registry.example.com/metallb/controller"
		speaker: image: repository:    "registry.example.com/metallb/speaker"
		"frr-k8s": {
			imagePullSecrets: [{name: "mirror"}]
			frrk8s: {
				image: repository: "registry.example.com/metallb/frr-k8s"
				frr: image: repository: "registry.example.com/frrouting/frr"
			}
		}
	}
}

"keepCRDs false lets the CRDs, and every pool in them, go on disable": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: application: spec: policies: [{type: "garbage-collect"}] @contains() @not()
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "lb"
	expect: components: metallb: properties: release: {name: "metallb", namespace: "lb"}
}

"refuses a namespace Kubernetes can't hold": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "MetalLB"
	expect: error:      =~"namespace"
}

"named clusters replace every cluster": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "edge-1"]
	expect: application: spec: policies: [{type: "topology", name: "metallb", properties: {clusters: ["local", "edge-1"], clusterLabelSelector?: _|_}}] @contains()
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {logLevel: "info", values: controller: logLevel: "debug"}
	expect: components: metallb: properties: values: {controller: logLevel: "debug", speaker: logLevel: "info"}
}

"releaseName takes over a release of another name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "lb"
	expect: components: metallb: properties: {
		release: name: "lb"
		healthStatus: [{resource: name: "lb-metallb-controller"}]
	}
}

"an upgrade takes MetalLB forward, from 0.16.1 to 0.16.2": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.16.1"
	expect: components: metallb: properties: chart: version: "0.16.2"
}

// vela def test applies no upgrades: rules (kubevela#7969): the refused downgrade is proved on k3d.

"the chart is refused below Kubernetes 1.33": test.#AddonRender & {
	addon: ".."
	facts: {vela: "v1.12.0", kubernetes: "v1.32.4"}
	expect: error: =~"Kubernetes >=1\\.33\\.0; the cluster is v1\\.32\\.4"
}
