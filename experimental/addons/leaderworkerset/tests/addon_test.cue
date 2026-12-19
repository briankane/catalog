import "vela/test"

_a: addon: ".."

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

// The identity a crate install stamps on each of the leaderworkerset crate's v1alpha1 definitions.
_crate: {
	kind:  string
	_name: string
	metadata: {
		name: "leaderworkerset-v1alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "leaderworkerset"
			"definition.oam.dev/crate-api-version": "v1alpha1"
			"definition.oam.dev/name":              _name
		}
	}
	spec: {crate: "leaderworkerset", apiVersion: "v1alpha1"}
}

_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-leaderworkerset"
	spec: components: [{
		name: "leaderworkerset-v1alpha1-defs"
		properties: objects: [_crate & {kind: "ComponentDefinition", _name: "leader-worker-set"}] @exact()
	}]
}]

// The CRD files at a release's tag.
_crds: {
	_v: string
	_base: "https://raw.githubusercontent.com/kubernetes-sigs/lws/v\(_v)/charts/lws/crds"
	out: "\(_base)/disaggregatedset.x-k8s.io_disaggregatedsetrolescalers.yaml \(_base)/disaggregatedset.x-k8s.io_disaggregatedsets.yaml \(_base)/leaderworkerset.x-k8s.io_leaderworkersets.yaml"
}

// --- the chart ---

"installs the pinned chart from its OCI repository by its v tag, without its CRDs, in lws-system": test.#AddonRender & _a & {
	expect: {
		components: lws: {
			type: "helmchart"
			dependsOn: [=~"^lws-crds-[0-9a-f]{10}$"]
			properties: {
				chart: {source: "oci://registry.k8s.io/lws/charts/lws", version: "v1.1.0", repoURL?: _|_}
				release: {name: "lws", namespace: "lws-system"}
				options: includeCRDs: false
				values: {
					replicaCount: 1
					pdb: {enabled: false} @exact()
					enablePrometheus:  false
					enableCertManager: false
					metadataProtection: {enabled: true} @exact()
					enableDisaggregatedSet?:   _|_
					featureGates?:             _|_
					computeDomainManagement?:  _|_
					gangSchedulingManagement?: _|_
					resources?:                _|_
					nodeSelector?:             _|_
					tolerations?:              _|_
					priorityClassName?:        _|_
					imagePullSecrets?:         _|_
					image?:                    _|_
				} @exact()
			}
		}
		components: "crate-leaderworkerset": _crateDefs
	}
}

"a Job applies the release's three CRDs from its tag, ahead of the chart": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^lws-crds-[0-9a-f]{10}$"
		type: "task"
		properties: env: [_, {name: "CRDS", value: (_crds & {_v: "1.1.0"}).out}, {name: "FIELD_MANAGER", value: "lws-addon"}] @exact()
	}] @contains()
}

"the CRDs come from a mirror when named": test.#AddonRender & _a & {
	parameter: crdsURL: "https://mirror.example.com/lws/"
	expect: application: spec: components: [{
		name: =~"^lws-crds-"
		properties: env: [_, {name: "CRDS", value: =~"^https://mirror.example.com/lws/v1.1.0/charts/lws/crds/disaggregatedset"}, _]
	}] @contains()
}

"names the three CRDs for the owners check": test.#AddonRender & _a & {
	expect: application: spec: workflow: steps: [{
		name: "install-owners"
		properties: crdNames: [
			"disaggregatedsetrolescalers.disaggregatedset.x-k8s.io",
			"disaggregatedsets.disaggregatedset.x-k8s.io",
			"leaderworkersets.leaderworkerset.x-k8s.io",
		] @exact()
	}] @contains()
}

"checks for another controller, deploys in one step, waits for the controller, then the crate": test.#AddonRender & _a & {
	expect: application: spec: workflow: steps: [
		{name: "install-owners"},
		{name: "guard"},
		{name: "guard-clean-up"},
		{name: "deploy", properties: policies: ["deploy-leaderworkerset"]},
		{name: "verify"},
		{name: "verify-clean-up"},
		{name: "crate-leaderworkerset"},
	] @exact()
}

"stays on the hub by default": test.#AddonRender & _a & {
	expect: application: spec: policies: [{type: "topology", name: "deploy-leaderworkerset", properties: {clusters: ["local"]} @exact()}] @contains()
}

"goes to the clusters named": test.#AddonRender & _a & {
	parameter: clusters: ["gpu-1"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-leaderworkerset", properties: clusters: ["gpu-1"]}] @contains()
}

// --- parameters onto the chart ---

"replicas and highAvailability: a PodDisruptionBudget over two controllers": test.#AddonRender & _a & {
	parameter: {replicas: 2, highAvailability: true}
	expect: components: lws: properties: values: {replicaCount: 2, pdb: enabled: true}
}

"two replicas without highAvailability get no PodDisruptionBudget, which the chart would make by default": test.#AddonRender & _a & {
	parameter: replicas: 2
	expect: components: lws: properties: values: {replicaCount: 2, pdb: enabled: false}
}

"refuses highAvailability on one replica": test.#AddonRender & _a & {
	parameter: highAvailability: true
	expect: error: =~"highAvailability needs replicas of 2 or more"
}

"monitoring turns on the ServiceMonitor": test.#AddonRender & _a & {
	parameter: monitoring: true
	expect: components: lws: properties: values: enablePrometheus: true
}

"certManager hands the certificates to cert-manager": test.#AddonRender & _a & {
	parameter: certManager: true
	expect: components: lws: properties: values: enableCertManager: true
}

"metadataProtection off turns the chart's admission policy off": test.#AddonRender & _a & {
	parameter: metadataProtection: false
	expect: components: lws: properties: values: metadataProtection: enabled: false
}

"feature gates go to the controller's configuration": test.#AddonRender & _a & {
	parameter: featureGates: {WorkloadAwareScheduling: true, SomethingNew: false}
	expect: components: lws: properties: values: {
		featureGates: {WorkloadAwareScheduling: true, SomethingNew: false} @exact()
		computeDomainManagement?: _|_
	}
}

"AutoComputeDomain on also grants the controller its ComputeDomain RBAC": test.#AddonRender & _a & {
	parameter: featureGates: AutoComputeDomain: true
	expect: components: lws: properties: values: {
		featureGates: {AutoComputeDomain: true} @exact()
		computeDomainManagement: enabled: true
	}
}

"AutoComputeDomain off grants nothing": test.#AddonRender & _a & {
	parameter: featureGates: AutoComputeDomain: false
	expect: components: lws: properties: values: computeDomainManagement?: _|_
}

"gangScheduler names the provider LeaderWorkerSet makes pod groups for": test.#AddonRender & _a & {
	parameter: gangScheduler: "volcano"
	expect: components: lws: properties: values: gangSchedulingManagement: {schedulerProvider: "volcano"} @exact()
}

"gangScheduler none, the default, sets no provider": test.#AddonRender & _a & {
	parameter: gangScheduler: "none"
	expect: components: lws: properties: values: gangSchedulingManagement?: _|_
}

"maps the Pods section onto the controller, and a registry onto its image": test.#AddonRender & _a & {
	parameter: {
		resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}
		nodeSelector: role: "infra"
		tolerations: [{key: "infra", operator: "Exists"}]
		priorityClassName: "system-cluster-critical"
		imageRegistry:     "registry.example.com/"
		imagePullSecrets: ["pull"]
	}
	expect: components: lws: properties: values: {
		resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}
		nodeSelector: {role: "infra"} @exact()
		tolerations: [{key: "infra", operator: "Exists"}] @exact()
		priorityClassName: "system-cluster-critical"
		imagePullSecrets: [{name: "pull"}] @exact()
		image: {manager: {repository: "registry.example.com/lws/lws"} @exact()} @exact()
	}
}

"refuses a resources key that is neither requests nor limits, which the chart would pass on to the Deployment": test.#AddonRender & _a & {
	parameter: resources: {cpu: "100m"}
	expect: error: =~"cpu: field not allowed"
}

"refuses a resource other than cpu or memory under requests": test.#AddonRender & _a & {
	parameter: resources: requests: {gpu: "1"}
	expect: error: =~"gpu: field not allowed"
}

"lets values win over what the parameters set": test.#AddonRender & _a & {
	parameter: {replicas: 2, values: {replicaCount: 3, leaderElection: leaseDuration: "60s"}}
	expect: components: lws: properties: values: {replicaCount: 3, leaderElection: leaseDuration: "60s"}
}

// --- versions ---

"takes the version with its v too": test.#AddonRender & _a & {
	parameter: version: "v1.1.0"
	expect: components: lws: properties: chart: version: "v1.1.0"
}

"1.0.0 turns on the DisaggregatedSet webhook, which 1.1 always installs, and has no metadata protection": test.#AddonRender & _a & {
	parameter: version: "1.0.0"
	expect: {
		components: lws: properties: {
			chart: version: "v1.0.0"
			values: {
				enableDisaggregatedSet: true
				metadataProtection?:    _|_
			}
		}
		application: spec: components: [{
			name: =~"^lws-crds-"
			properties: env: [_, {name: "CRDS", value: (_crds & {_v: "1.0.0"}).out}, _]
		}] @contains()
	}
}

"refuses a minor the addon doesn't know": test.#AddonRender & _a & {
	parameter: version: "1.2.0"
	expect: error:      =~"leaderworkerset 1.2.0 is not a release this addon knows \\(1.0, 1.1\\)"
}

"refuses a release before 1.0, which has no DisaggregatedSet": test.#AddonRender & _a & {
	parameter: version: "0.8.0"
	expect: error:      =~"version v0.8.0 is major 0: this addon has definitions for major 1"
}

"refuses a range, as the CRDs Job applies one release's CRDs": test.#AddonRender & _a & {
	parameter: {installWith: "flux", version: "~1.1.0"}
	expect: error: =~"range"
}

// --- other installers, and none ---

"installWith flux reads the chart from an OCI HelmRepository, by its v tag, without its CRDs": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: components: lws: {
		type: "k8s-objects"
		properties: objects: [{
			kind: "HelmRepository"
			spec: {url: "oci://registry.k8s.io/lws/charts", type: "oci"}
		}, {
			kind: "HelmRelease"
			spec: {
				releaseName:     "lws"
				targetNamespace: "lws-system"
				chart: spec: {chart: "lws", version: "v1.1.0"}
				install: crds: "Skip"
				values: replicaCount: 1
			}
		}]
	}
}

"installWith argo renders an Argo CD Application at the v tag": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: components: lws: {
		type: "k8s-objects"
		properties: objects: [{
			kind: "Application"
			spec: {
				source: {
					repoURL:        "oci://registry.k8s.io/lws/charts/lws"
					targetRevision: "v1.1.0"
					helm: {releaseName: "lws", skipCrds: true, values: =~"replicaCount: 1\n"}
				}
				destination: namespace: "lws-system"
			}
		}]
	}
}

"chartInstall false installs the definitions alone: no chart, no CRDs Job, no checks": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: {
		application: _noChart
		application: spec: components: [{name: =~"^(lws-crds|guard|verify)-"}] @contains() @not()
		components: "crate-leaderworkerset": _crateDefs
	}
}
