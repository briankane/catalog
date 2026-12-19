import "vela/test"

_repo: "https://prometheus-community.github.io/helm-charts"

// The guard that the host port is free, then its clean-up, ahead of the deploy, on every cluster the topology places
// node-exporter.
_guard: [{
	name: "guard"
	type: "deploy"
	properties: policies: ["deploy-node-exporter", "node-exporter-guard"] @exact()
}, {
	name: "guard-clean-up"
	type: "node-exporter-install-check"
	properties: {check: "remove", policies: ["deploy-node-exporter"]}
}]
_deploy: {
	name: "deploy"
	type: "deploy"
	properties: policies: ["node-exporter-components", "deploy-node-exporter"] @exact()
}

"installs node-exporter 6.0.1 on the host network into o11y-system on every cluster, scraped through annotations": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "node-exporter": {
			type: "helmchart"
			properties: {
				chart: {source: "prometheus-node-exporter", repoURL: _repo, version: "6.0.1"} @exact()
				release: {name: "node-exporter", namespace: "o11y-system"} @exact()
				values: {
					fullnameOverride: "node-exporter"
					image: {distroless: true, pullPolicy: "IfNotPresent"} @exact()
					hostNetwork: true
					service: {
						port:       9100
						targetPort: 9100
						labels: {jobLabel: "node-exporter"} @exact()
						annotations: {"prometheus.io/port": "9100", "prometheus.io/path": "/metrics"} @exact()
					} @exact()
					podLabels: {jobLabel: "node-exporter"} @exact()
					prometheusScrape: true
					prometheus: {monitor: {enabled: false} @exact()} @exact()
					resources: {requests: {cpu: "10m", memory: "32Mi"}, limits: {memory: "64Mi"} @exact()} @exact()
					tolerations: [{operator: "Exists"}] @exact()
					extraArgs?:         _|_
					nodeSelector?:      _|_
					affinity?:          _|_
					priorityClassName?: _|_
					imagePullSecrets?:  _|_
					kubeRBACProxy?:     _|_
				} @exact()
			}
		}
		// No ServiceMonitor, so no CRDs needed anywhere.
		components: "node-exporter-crds"?: _|_
		application: spec: {
			policies: [
				{type: "take-over", name: "node-exporter-take-over", properties: rules: [
					{selector: {componentNames: ["node-exporter"], resourceTypes: ["ConfigMap"], resourceNames: ["node-exporter-helm-release"]} @exact()},
				] @exact()},
				{type: "override", name: "node-exporter-guard", properties: selector: ["node-exporter-guard-access", "node-exporter-migrations", =~"^guard-[0-9a-f]{10}$"]},
				{type: "apply-once", name: "node-exporter-guard-once"},
				{type: "topology", name: "deploy-node-exporter", properties: {clusterLabelSelector: {}} @exact()},
				{type: "override", name: "node-exporter-components", properties: selector: ["node-exporter"]},
				{type: "garbage-collect", name: "node-exporter-keep-0x", properties: rules: [{selector: componentNames: ["addon-node-exporter-ns"], propagation: "orphan"}]},
			] @exact()
			workflow: steps: [{name: "install-owners"}, _guard[0], _guard[1], _deploy] @exact()
		}
	}
}

"chartInstall false installs nothing, so checks no port": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "node-exporter"?: _|_
		application: spec: {
			components: [] @exact()
			policies: [{type: "override", name: "node-exporter-components"}] @contains() @not()
			workflow?: _|_
		}
	}
}

"installWith flux installs through a HelmRelease, then waits for it": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "node-exporter": {
			type: "k8s-objects"
			properties: objects: [{kind: "HelmRepository"}, {
				kind: "HelmRelease"
				spec: {
					releaseName:     "node-exporter"
					targetNamespace: "o11y-system"
					chart: spec: {chart: "prometheus-node-exporter", version: "6.0.1"}
					values: {fullnameOverride: "node-exporter", hostNetwork: true}
				}
			}]
		}
		application: spec: workflow: steps: [
			{name: "install-owners"},
			_guard[0],
			_guard[1],
			_deploy,
			{name: "install-ready", type: "node-exporter-install-check", properties: {check: "ready", installWith: "flux", policies: ["deploy-node-exporter"]}},
		] @exact()
		plan: {scenarios: {flux: true, argo: false}, dependencies: [{name: "fluxcd", version: ">=4.0.0"}]}
	}
}

"installWith argo installs through an Argo CD Application, then waits for it": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "node-exporter": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "Application"
				metadata: namespace: "argocd"
				spec: source: {repoURL: _repo, chart: "prometheus-node-exporter", targetRevision: "6.0.1", helm: releaseName: "node-exporter"}
			}]
		}
		application: spec: workflow: steps: [{name: "install-ready", properties: installWith: "argo"}] @contains()
		plan: {scenarios: {flux: false, argo: true}, dependencies: [{name: "argocd", version: ">=1.0.0"}]}
	}
}

"version takes another chart in major 6": test.#AddonRender & {
	addon: ".."
	parameter: version: "6.0.0"
	expect: components: "node-exporter": properties: chart: version: "6.0.0"
}

"version takes a range within major 6": test.#AddonRender & {
	addon: ".."
	parameter: version: "^6.0.0"
	expect: components: "node-exporter": properties: chart: version: "^6.0.0"
}

"a chart below 6.0.0 is refused: extraArgs replaced the default flags there": test.#AddonRender & {
	addon: ".."
	parameter: version: "5.0.0"
	expect: error: =~"version 5.0.0 is major 5"
}

"a new chart major is refused until an addon release takes it": test.#AddonRender & {
	addon: ".."
	parameter: version: "7.0.0"
	expect: error: =~"version 7.0.0 is major 7"
}

"an unbounded range is refused": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=6.0.0"
	expect: error: =~"version >=6.0.0 has no upper bound"
}

"namespace moves the release and the port check": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "monitoring"
	expect: {
		components: "node-exporter": properties: release: namespace: "monitoring"
		application: spec: components: [{name: =~"^guard-", properties: cmd: [=~#""namespace":"monitoring""#] @contains()}] @contains()
	}
}

"clusters names the clusters to run on": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "spoke-eu"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-node-exporter", properties: {clusters: ["local", "spoke-eu"]} @exact()}] @contains()
}

"monitoring swaps the scrape annotations for a ServiceMonitor whose job is node-exporter": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: "node-exporter": properties: values: {
		prometheusScrape: false
		prometheus: {monitor: {enabled: true, jobLabel: "jobLabel"} @exact()} @exact()
		service: {port: 9100, targetPort: 9100, labels: {jobLabel: "node-exporter"} @exact()} @exact()
		podLabels: {jobLabel: "node-exporter"} @exact()
	}
}

"port moves node_exporter, the Service and so the host port, the annotation and the check with it": test.#AddonRender & {
	addon: ".."
	parameter: port: 9101
	expect: {
		components: "node-exporter": properties: values: service: {
			port:       9101
			targetPort: 9101
			annotations: {"prometheus.io/port": "9101", "prometheus.io/path": "/metrics"} @exact()
		}
		application: spec: components: [{name: =~"^guard-", properties: cmd: [=~#""port":9101"#] @contains()}] @contains()
	}
}

"a port out of range is refused": test.#AddonRender & {
	addon: ".."
	parameter: port: 70000
	expect: error: =~"70000"
}

"hostNetwork false runs on the pod network, which takes no node port, so there's nothing to check": test.#AddonRender & {
	addon: ".."
	parameter: hostNetwork: false
	expect: {
		components: "node-exporter": properties: values: hostNetwork: false
		components: "node-exporter-guard-access"?: _|_
		components: "node-exporter-migrations"?: _|_
		application: spec: workflow: steps: [{name: "install-owners"}, _deploy] @exact()
	}
}

"args add flags after the chart's own": test.#AddonRender & {
	addon: ".."
	parameter: args: ["--collector.systemd", "--collector.processes"]
	expect: components: "node-exporter": properties: values: {
		extraArgs: ["--collector.systemd", "--collector.processes"] @exact()
		defaultArgs?: _|_
	}
}

"resources replaces the default requests and limit whole": test.#AddonRender & {
	addon: ".."
	parameter: resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "128Mi"}
	expect: components: "node-exporter": properties: values: resources: {requests: {cpu: "50m", memory: "64Mi"} @exact(), limits: {memory: "128Mi"} @exact()} @exact()
}

"a malformed memory is refused": test.#AddonRender & {
	addon: ".."
	parameter: resources: requests: memory: "lots"
	expect: error: =~"lots"
}

"tolerations replaces tolerating every taint": test.#AddonRender & {
	addon: ".."
	parameter: tolerations: [{key: "dedicated", operator: "Equal", value: "gpu", effect: "NoSchedule"}]
	expect: components: "node-exporter": properties: values: tolerations: [{key: "dedicated", operator: "Equal", value: "gpu", effect: "NoSchedule"}] @exact()
}

"nodeSelector, affinity and priorityClassName reach every pod": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeSelector: "node-role.kubernetes.io/worker": "true"
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["amd64"]}]}]
		priorityClassName: "system-node-critical"
	}
	expect: components: "node-exporter": properties: values: {
		nodeSelector: {"node-role.kubernetes.io/worker": "true"} @exact()
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/arch", operator: "In", values: ["amd64"]}]}]
		priorityClassName: "system-node-critical"
	}
}

"imagePullPolicy reaches the image": test.#AddonRender & {
	addon: ".."
	parameter: imagePullPolicy: "Always"
	expect: components: "node-exporter": properties: values: image: pullPolicy: "Always"
}

"imageRegistry moves node_exporter's image and kube-rbac-proxy's": test.#AddonRender & {
	addon: ".."
	parameter: imageRegistry: "registry.example.com/"
	expect: components: "node-exporter": properties: values: {
		image: {distroless: true, pullPolicy: "IfNotPresent", registry: "registry.example.com"} @exact()
		kubeRBACProxy: {image: {registry: "registry.example.com"} @exact()} @exact()
	}
}

"imagePullSecrets name the Secrets": test.#AddonRender & {
	addon: ".."
	parameter: imagePullSecrets: ["pull"]
	expect: components: "node-exporter": properties: values: imagePullSecrets: [{name: "pull"}] @exact()
}

"values win over what the parameters set": test.#AddonRender & {
	addon: ".."
	parameter: {
		port: 9101
		values: {
			service: port: 9200
			image: distroless: false
			defaultArgs: ["--collector.disable-defaults"]
		}
	}
	expect: components: "node-exporter": properties: values: {
		service: {port: 9200, targetPort: 9101}
		image: distroless: false
		defaultArgs: ["--collector.disable-defaults"] @exact()
	}
}
