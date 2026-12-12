package main

import "strings"

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

// The Gateway API plugin, copied from its image into a volume the controller loads it from: one image serves every
// node platform, and a mirror serves it where GitHub's release downloads can't be reached.
_pluginImage: [if _registry != "" {_registry}, "ghcr.io"][0] + "/argoproj-labs/rollouts-plugin-trafficrouter-gatewayapi:\(parameter.gatewayAPIPluginVersion)"
_routers: [
	if parameter.gatewayAPI {{name: "argoproj-labs/gatewayAPI", location: "file:///plugins/rollouts-plugin-trafficrouter-gatewayapi"}},
	if parameter.trafficRouterPlugins != _|_ for p in parameter.trafficRouterPlugins {p},
]

// Where the controller and the dashboard take their pod settings.
_pods: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
	if _registry != "" {image: registry: *_registry | _}
}

if parameter.highAvailability if parameter.replicas < 2 {
	_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one controller blocks every node drain": true & false
}

_install: {
	// The CRDs the charts install, for the owners check to read by name.
	crdNames: [
		"analysisruns.argoproj.io",
		"analysistemplates.argoproj.io",
		"clusteranalysistemplates.argoproj.io",
		"experiments.argoproj.io",
		"rollouts.argoproj.io",
	]

	name:      "argo-rollouts"
	namespace: parameter.namespace
	chart: {
		source:  "argo-rollouts"
		repoURL: "https://argoproj.github.io/argo-helm"
		version: parameter.version
		// The first chart with Argo Rollouts 1.10, whose API the definitions write.
		minVersion: "2.43.0"
		majors: [2]
	}
	// The chart ships its CRDs in templates/, so an upgrade updates them. They are always kept: every Rollout goes with
	// them, and its ReplicaSets with it, while the Deployments it took over sit at no replicas.
	keepCRDs: true
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// Names the controller, its Services and its ConfigMap argo-rollouts, whatever the release is called.
		fullnameOverride: *"argo-rollouts" | _
		installCRDs:      *true | _
		keepCRDs:         *true | _
		controller: {
			replicas: *parameter.replicas | _
			pdb: {
				enabled: *parameter.highAvailability | _
				if parameter.highAvailability {minAvailable: *1 | _}
			}
			metrics: {
				enabled: *parameter.monitoring | _
				serviceMonitor: enabled: *parameter.monitoring | _
			}
			if parameter.gatewayAPI {
				initContainers: *[{
					name:  "gateway-api-plugin"
					image: _pluginImage
					command: ["/bin/sh", "-c", "cp /bin/rollouts-plugin-trafficrouter-gatewayapi /plugins/"]
					volumeMounts: [{name: "plugins", mountPath: "/plugins"}]
					securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, runAsNonRoot: true, capabilities: drop: ["ALL"]}
				}] | _
				volumes: *[{name: "plugins", emptyDir: {}}] | _
				volumeMounts: *[{name: "plugins", mountPath: "/plugins"}] | _
			}
			if len(_routers) > 0 {trafficRouterPlugins: *_routers | _}
			if parameter.metricProviderPlugins != _|_ {metricProviderPlugins: *parameter.metricProviderPlugins | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			_pods
		}
		dashboard: {
			enabled:  *parameter.dashboard | _
			readonly: *parameter.dashboardReadOnly | _
			if parameter.highAvailability && parameter.dashboard {pdb: {enabled: *true | _, minAvailable: *1 | _}}
			_pods
		}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	}
}

_chartNames: [for c in _install.components {c.name}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, _topology]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-argo-rollouts"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}, {
			// VelaUX reads the resource tree rules on the hub, wherever the controller runs.
			type: "topology"
			name: "deploy-argo-rollouts-hub"
			properties: clusters: ["local"]
		}, if len(_chartNames) > 0 {
			type: "override"
			name: "argo-rollouts-chart"
			properties: selector: _chartNames
		}, {
			type: "override"
			name: "argo-rollouts-hub"
			properties: selector: [_topology.name]
		}]
		// The shared install's steps around these deploy steps; with no chart, the hub's alone.
		workflow: steps: _install.steps
	}
}

// The chart deploys where deploy-argo-rollouts places it, and the topology component on the hub.
_install: {
	topologies: ["deploy-argo-rollouts"]
	deploySteps: [if len(_chartNames) > 0 {
		name: "deploy"
		type: "deploy"
		properties: policies: ["deploy-argo-rollouts", "argo-rollouts-chart"]
	}, {
		name: "deploy-hub"
		type: "deploy"
		properties: policies: ["deploy-argo-rollouts-hub", "argo-rollouts-hub"]
	}]
}
