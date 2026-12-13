import (
	"strings"
	"vela/test"
)

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// flink/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-flink"
	spec: components: [{
		properties: {
			objects: [
				for k, names in {
					ComponentDefinition: ["deployment", "session-job"]
					WorkflowStepDefinition: ["snapshot"]
				} for n in names {
					kind: k
					metadata: name: "flink-v1alpha1-\(n)"
					spec: {crate: "flink", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_raw: "https://raw.githubusercontent.com/apache/flink-kubernetes-operator"

// The CRD files the Job applies for an operator release: four from 1.14, three before.
_crds: {
	_v:    string
	_base: string | *_raw
	_f: [string, ...string] | *["flinkbluegreendeployments", "flinkdeployments", "flinksessionjobs", "flinkstatesnapshots"]
	out: strings.Join([for f in _f {"\(_base)/release-\(_v)/helm/flink-kubernetes-operator/crds/\(f).flink.apache.org-v1.yml"}], " ")
}

// The Job applying the operator's CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^flink-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["flink-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "flink-addon"}] @exact()
	}
}

_repo: "https://archive.apache.org/dist/flink/flink-kubernetes-operator-1.16.1/"

"installs the operator 1.16.1 from archive.apache.org into flink-operator, its CRDs from a Job first": test.#AddonRender & {
	addon: ".."
	expect: {
		components: flink: {
			type: "helmchart"
			dependsOn: [=~"^flink-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "flink-kubernetes-operator", repoURL: _repo, version: "1.16.1"}
				release: {name: "flink", namespace: "flink-operator"}
				options: includeCRDs: false
				values: {
					image: {tag: "1.16.1"} @exact()
					webhook: {create: true} @exact()
					operatorServiceAccount: {name: "flink-kubernetes-operator"} @exact()
					jobServiceAccount: {create: false} @exact()
					rbac: {jobRole: create: false, jobRoleBinding: create: false} @exact()
					replicas:              1
					strategy?:             _|_
					defaultConfiguration?: _|_
					metrics?:              _|_
					watchNamespaces?:      _|_
					operatorPod?:          _|_
					imagePullSecrets?:     _|_
				} @exact()
			}
		}
		components: "crate-flink":                  _crateDefs
		components: "flink-pod-monitor"?: _|_
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "1.16.1"}).out}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-flink-kubernetes-operator", properties: {clusterLabelSelector: {}, clusters?: _|_}},
				{name: "flink-crds-clean-up", type: "garbage-collect"},
			] @contains()
		}
		plan: dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
	}
}

"the operator's CRDs are named for the owners check": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{
		name: "install-owners"
		properties: crdNames: [
			"flinkbluegreendeployments.flink.apache.org",
			"flinkdeployments.flink.apache.org",
			"flinksessionjobs.flink.apache.org",
			"flinkstatesnapshots.flink.apache.org",
		] @exact()
	}] @contains()
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "flink-crds-access": properties: objects: [{
		kind: "ServiceAccount"
	}, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
	}, {
		kind: "ClusterRoleBinding"
	}] @exact()
}

"1.13.0 has no blue/green deployments, so three CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.13.0"
	expect: {
		components: flink: properties: {
			chart: {repoURL: "https://archive.apache.org/dist/flink/flink-kubernetes-operator-1.13.0/", version: "1.13.0"}
			values: image: tag: "1.13.0"
		}
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "1.13.0", _f: ["flinkdeployments", "flinksessionjobs", "flinkstatesnapshots"]}).out}, _]}] @contains()
			workflow: steps: [{
				name: "install-owners"
				properties: crdNames: ["flinkdeployments.flink.apache.org", "flinksessionjobs.flink.apache.org", "flinkstatesnapshots.flink.apache.org"] @exact()
			}] @contains()
		}
	}
}

"refuses an operator older than 1.13.0": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.12.1"
	expect: error:      =~"version 1\\.12\\.1 is older than 1\\.13\\.0"
}

"refuses a range, since each release's chart has a repository of its own": test.#AddonRender & {
	addon: ".."
	parameter: version: "~1.16.0"
	expect: error:      =~"version ~1\\.16\\.0 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"refuses a major the addon has no definitions for": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.0.0"
	expect: error:      =~"version 2\\.0\\.0 is major 2: this addon has definitions for major 1"
}

"chart.repoURL installs from a mirror": test.#AddonRender & {
	addon: ".."
	parameter: chart: repoURL: "https://charts.example.com/flink/"
	expect: components: flink: properties: chart: repoURL: "https://charts.example.com/flink/"
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/flink-kubernetes-operator/"
	expect: application: spec: components: [_crdsJob & {
		properties: env: [_, {value: (_crds & {_v: "1.16.1", _base: "https://mirror.example.com/flink-kubernetes-operator"}).out}, _]
	}] @contains()
}

"namespace moves the release": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "streaming"
	expect: components: flink: properties: release: namespace: "streaming"
}

"createWebhook false leaves the webhook out, and cert-manager with it": test.#AddonRender & {
	addon: ".."
	parameter: createWebhook: false
	expect: {
		components: flink: properties: values: webhook: create: false
		plan: {
			dependencies: [{name: "cert-manager"}] @contains() @not()
			scenarios: webhook: false
		}
	}
}

"watchNamespaces narrows the operator to them": test.#AddonRender & {
	addon: ".."
	parameter: watchNamespaces: ["analytics", "fraud"]
	expect: components: flink: properties: values: watchNamespaces: ["analytics", "fraud"]
}

"replicas above one turn on leader election and a rolling update": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: flink: properties: values: {
		replicas: 2
		strategy: {type: "RollingUpdate"} @exact()
		defaultConfiguration: {
			"config.yaml": =~"(?m)^kubernetes\\.operator\\.leader-election\\.enabled: true\nkubernetes\\.operator\\.leader-election\\.lease-name: flink-operator-lease$"
		} @exact()
	}
}

"the operator's configuration keeps the chart's own lines": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: components: flink: properties: values: defaultConfiguration: "config.yaml": =~"(?m)^kubernetes\\.operator\\.reconcile\\.interval: 15 s$"
}

"refuses no replicas": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 0
	expect: error:       =~"replicas"
}

"monitoring serves the operator's metrics and adds a PodMonitor for them": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: {
		components: flink: properties: values: {
			metrics: {port: 9999} @exact()
			defaultConfiguration: "config.yaml": =~"(?m)^kubernetes\\.operator\\.metrics\\.reporter\\.prom\\.factory\\.class: org\\.apache\\.flink\\.metrics\\.prometheus\\.PrometheusReporterFactory\nkubernetes\\.operator\\.metrics\\.reporter\\.prom\\.port: 9999$"
			strategy?: _|_
		}
		components: "flink-pod-monitor": properties: objects: [{
			apiVersion: "monitoring.coreos.com/v1"
			kind:       "PodMonitor"
			metadata: {name: "flink-kubernetes-operator", namespace: "flink-operator"}
			spec: {
				selector: matchLabels: {"app.kubernetes.io/name": "flink-kubernetes-operator"} @exact()
				podMetricsEndpoints: [{port: "metrics"}] @exact()
			}
		}] @exact()
	}
}

"createJobServiceAccount gives hand-written FlinkDeployments the chart's flink account": test.#AddonRender & {
	addon: ".."
	parameter: createJobServiceAccount: true
	expect: components: flink: properties: values: {
		jobServiceAccount: create: true
		rbac: {jobRole: create: true, jobRoleBinding: create: true}
	}
}

"pod settings reach the operator's pod": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: {requests: {cpu: "250m", memory: "512Mi"}, limits: memory: "1Gi"}
		nodeSelector: pool: "system"
		tolerations: [{key: "system", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 10, preference: matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: flink: properties: values: operatorPod: {
		resources: {requests: {cpu: "250m", memory: "512Mi"}, limits: memory: "1Gi"}
		nodeSelector: pool: "system"
		tolerations: [{key: "system", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: preferredDuringSchedulingIgnoredDuringExecution: [{weight: 10}]
		priorityClassName: "system-cluster-critical"
	} @exact()
}

"refuses an affinity term with no topology key": test.#AddonRender & {
	addon: ".."
	parameter: affinity: podAntiAffinity: requiredDuringSchedulingIgnoredDuringExecution: [{labelSelector: matchLabels: app: "x"}]
	expect: error: =~"topologyKey"
}

"imageRegistry pulls the operator from a mirror, at the version's tag": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror-pull"]}
	expect: components: flink: properties: values: {
		image: {repository: "registry.example.com/apache/flink-kubernetes-operator", tag: "1.16.1"} @exact()
		imagePullSecrets: [{name: "mirror-pull"}] @exact()
	}
}

"values win over a parameter's mapping": test.#AddonRender & {
	addon: ".."
	parameter: {replicas: 2, values: {replicas: 3, image: tag: "1c895a3"}}
	expect: components: flink: properties: values: {replicas: 3, image: tag: "1c895a3"}
}

"values reach the chart where no parameter goes": test.#AddonRender & {
	addon: ".."
	parameter: values: operatorPod: topologySpreadConstraints: [{maxSkew: 1, topologyKey: "zone", whenUnsatisfiable: "DoNotSchedule"}]
	expect: components: flink: properties: values: operatorPod: topologySpreadConstraints: [{maxSkew: 1}]
}

"flux: a HelmRepository for the version's own repository, a HelmRelease that skips the CRDs, after the Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: flink: {
			type: "k8s-objects"
			dependsOn: [=~"^flink-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: _repo
			}, {
				kind: "HelmRelease"
				spec: {
					targetNamespace: "flink-operator"
					chart: spec: {chart: "flink-kubernetes-operator", version: "1.16.1"}
					install: crds: "Skip"
					upgrade: crds: "Skip"
					values: image: tag: "1.16.1"
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application from the version's repository that skips the CRDs": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: flink: properties: objects: [{
			kind: "Application"
			spec: {
				source: {repoURL: _repo, chart: "flink-kubernetes-operator", targetRevision: "1.16.1", helm: {skipCrds: true, values: =~"tag: 1\\.16\\.1"}}
				destination: namespace: "flink-operator"
			}
		}] @exact()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the definitions and tree rules alone, with no cert-manager": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-flink": _crateDefs
		components: "flink-relation": type: "k8s-objects"
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			workflow: steps: [{name: "deploy-hub", properties: policies: ["deploy-hub", "flink-relation"]}] @contains()
		}
		components: "flink-crds-access"?: _|_
		components: flink?:             _|_
		plan: dependencies: [{name: "cert-manager"}] @contains() @not()
	}
}

"named clusters replace every cluster, and the tree rules stay on the hub": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["spoke-1"]
	expect: application: spec: {
		policies: [
			{type: "topology", name: "deploy-flink-kubernetes-operator", properties: {clusters: ["spoke-1"], clusterLabelSelector?: _|_}},
			{type: "topology", name: "deploy-hub", properties: clusters: ["local"]},
		] @contains()
	}
}

"the chart deploys to the addon's clusters, the tree rules to the hub alone": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [
			{type: "override", name: "flink-chart", properties: selector: ["flink", "flink-crds-access", =~"^flink-crds-"]},
			{type: "override", name: "flink-relation", properties: selector: ["flink-relation"]},
		] @contains()
		workflow: steps: [
			{name: "install-owners"},
			{name: "deploy", type: "deploy", properties: policies: ["deploy-flink-kubernetes-operator", "flink-chart"]},
			{name: "deploy-hub", type: "deploy", properties: policies: ["deploy-hub", "flink-relation"]},
		] @contains()
	}
}

"the tree rules show a FlinkDeployment's Deployments, Services, ConfigMaps and Ingress in VelaUX": test.#AddonRender & {
	addon: ".."
	expect: components: "flink-relation": properties: objects: [{
		kind: "ConfigMap"
		metadata: {
			name:      "flink-relation"
			namespace: "vela-system"
			labels: {"rules.oam.dev/resources": "true", "rules.oam.dev/resource-format": "yaml"}
		}
		data: rules: =~"kind: FlinkDeployment"
	}] @exact()
}

// 1.4.0's parameters, as an upgrade carries them forward.

"1.4.0's imageRepository, set to a mirror, becomes the image's repository at the version's tag": test.#AddonRender & {
	addon: ".."
	parameter: imageRepository: "registry.example.com/apache/flink-kubernetes-operator"
	expect: components: flink: properties: values: image: {repository: "registry.example.com/apache/flink-kubernetes-operator", tag: "1.16.1"} @exact()
}

"1.4.0's default imageRepository is ignored, so the chart's own image is used": test.#AddonRender & {
	addon: ".."
	parameter: imageRepository: "apache/flink-kubernetes-operator"
	expect: components: flink: properties: values: image: {tag: "1.16.1"} @exact()
}

"1.4.0's imageTag, upgradeCRD and flinkOperatorVersion are accepted and ignored": test.#AddonRender & {
	addon: ".."
	parameter: {imageTag: "latest", upgradeCRD: true, flinkOperatorVersion: "1.9.0"}
	expect: components: flink: properties: {
		chart: version: "1.16.1"
		values: image: {tag: "1.16.1"} @exact()
	}
}

"1.4.0's createWebhook false, as VelaUX stored it, keeps the webhook off": test.#AddonRender & {
	addon: ".."
	parameter: {createWebhook: false, createJobServiceAccount: false, namespace: "flink-operator"}
	expect: {
		components: flink: properties: values: {webhook: create: false, jobServiceAccount: create: false}
		plan: dependencies: [{name: "cert-manager"}] @contains() @not()
	}
}
