package main

import "strings"

_repo: "https://charts.chaos-mesh.org"

// Upstream's socket for each runtime, from its Helm install guide. Docker is left out: dockershim is gone from every
// Kubernetes the addon supports.
_runtimes: {
	containerd: {runtime: "containerd", socketPath: "/run/containerd/containerd.sock"}
	k3s: {runtime: "containerd", socketPath: "/run/k3s/containerd/containerd.sock"}
	microk8s: {runtime: "containerd", socketPath: "/var/snap/microk8s/common/run/containerd.sock"}
	crio: {runtime: "crio", socketPath: "/var/run/crio/crio.sock"}
}
_daemon: {
	runtime: _runtimes[parameter.runtime].runtime
	socketPath: [if parameter.socketPath != _|_ {parameter.socketPath}, _runtimes[parameter.runtime].socketPath][0]
}

// What a pod setting reaches: the controller, dashboard and DNS server. The daemon takes tolerations alone, as it
// runs on every node it can.
_placement: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}

let CRDs = strings.TrimSuffix(parameter.crdsURL, "/")
let NS = parameter.namespace

_install: {
	// Every CRD the CRDs Job applies, for the owners check to read by name.
	crdNames: [
		"awschaos.chaos-mesh.org", "azurechaos.chaos-mesh.org", "blockchaos.chaos-mesh.org", "dnschaos.chaos-mesh.org",
		"gcpchaos.chaos-mesh.org", "httpchaos.chaos-mesh.org", "iochaos.chaos-mesh.org", "jvmchaos.chaos-mesh.org",
		"kernelchaos.chaos-mesh.org", "networkchaos.chaos-mesh.org", "physicalmachinechaos.chaos-mesh.org",
		"physicalmachines.chaos-mesh.org", "podchaos.chaos-mesh.org", "podhttpchaos.chaos-mesh.org",
		"podiochaos.chaos-mesh.org", "podnetworkchaos.chaos-mesh.org", "remoteclusters.chaos-mesh.org",
		"schedules.chaos-mesh.org", "statuschecks.chaos-mesh.org", "stresschaos.chaos-mesh.org", "timechaos.chaos-mesh.org",
		"workflownodes.chaos-mesh.org", "workflows.chaos-mesh.org",
	]

	name:      "chaos-mesh"
	namespace: NS
	chart: {
		source:  "chaos-mesh"
		repoURL: _repo
		version: parameter.version
		// 2.8 is the only line whose supported Kubernetes reaches 1.33.
		minVersion: "2.8.0"
		majors: [2]
		// The chart makes its certificates anew on every render, with a random rollme annotation that restarts the
		// controller and daemon to load them. Argo CD leaves all three out of its diff: otherwise every fresh render
		// rotates the certificates and restarts both.
		ignoreDifferences: [
			for s in ["chaos-mesh-webhook-certs", "chaos-mesh-daemon-certs", "chaos-mesh-daemon-client-certs", "chaos-mesh-chaosd-client-certs"] {
				{group: "", kind: "Secret", name: s, jsonPointers: ["/data"]}
			},
			for w in [["MutatingWebhookConfiguration", "chaos-mesh-mutation"], ["ValidatingWebhookConfiguration", "chaos-mesh-validation"], ["ValidatingWebhookConfiguration", "chaos-mesh-validation-auth"]] {
				{group: "admissionregistration.k8s.io", kind: w[0], name: w[1], jqPathExpressions: [".webhooks[].clientConfig.caBundle"]}
			},
			for w in [["Deployment", "chaos-controller-manager"], ["DaemonSet", "chaos-daemon"]] {
				{group: "apps", kind: w[0], name: w[1], jsonPointers: ["/spec/template/metadata/annotations/rollme"]}
			},
		]
	}
	// Nothing to keep: the chart's crds/ never install, and KubeVela never tracks what the CRDs Job applies.
	keepCRDs: false
	// One manifest per release holds all 23 CRDs, more than a client-side apply or a Helm release Secret can hold.
	crdJob: urls: ["\(CRDs)/v\(parameter.version)/manifests/crd.yaml"]

	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		timezone: *parameter.timezone | _
		// pprof listens on :10081 unless told not to.
		enableProfiling: *false | _
		controllerManager: {
			replicaCount: *parameter.replicas | _
			// The chart's RBAC reads targetNamespace, so it moves with the release.
			targetNamespace:       *NS | _
			enableFilterNamespace: *parameter.filterNamespaces | _
			// The chart's own pause image is amd64 only, so pod-failure can't start on arm64 nodes.
			podChaos: podFailure: pauseImage: *"registry.k8s.io/pause:3.10" | _
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			_placement
		}
		chaosDaemon: {
			runtime:    *_daemon.runtime | _
			socketPath: *_daemon.socketPath | _
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		}
		dashboard: {
			create: *parameter.dashboard.enabled | _
			// Sign-in with a ServiceAccount token; it also runs the webhook that checks who may run an experiment.
			securityMode: *true | _
			if parameter.dashboard.enabled {
				service: type: *"ClusterIP" | _
				persistentVolume: {
					enabled: *parameter.dashboard.persistence | _
					if parameter.dashboard.persistence {
						size: *parameter.dashboard.size | _
						storageClassName: *[if parameter.dashboard.storageClass != _|_ {parameter.dashboard.storageClass}, ""][0] | _
					}
				}
				_placement
			}
		}
		dnsServer: {
			targetNamespace: *NS | _
			_placement
		}
		webhook: certManager: enabled: *parameter.certManager | _
		if parameter.imageRegistry != _|_ {images: registry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	}
}

if parameter.highAvailability if parameter.replicas < 2 {
	_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one replica blocks every node drain": true & false
}

// The chart's pod labels, the same on every installer.
_pods: {"app.kubernetes.io/name": "chaos-mesh"}
_extras: [
	if parameter.highAvailability {
		apiVersion: "policy/v1"
		kind:       "PodDisruptionBudget"
		metadata: {name: "chaos-controller-manager", namespace: NS}
		spec: {
			minAvailable: 1
			selector: matchLabels: {_pods, "app.kubernetes.io/component": "controller-manager"}
		}
	},
	// The chart's own Prometheus is a 2.18 of its own, so the addon scrapes with the Prometheus operator instead: the
	// controller and daemon on their http ports, the dashboard on metric.
	if parameter.monitoring {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "chaos-mesh", namespace: NS}
		spec: {
			selector: {
				matchLabels: _pods
				matchExpressions: [{key: "app.kubernetes.io/component", operator: "In", values: ["controller-manager", "chaos-daemon"]}]
			}
			podMetricsEndpoints: [{port: "http", path: "/metrics"}]
		}
	},
	if parameter.monitoring if parameter.dashboard.enabled {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {name: "chaos-dashboard", namespace: NS}
		spec: {
			selector: matchLabels: {_pods, "app.kubernetes.io/component": "chaos-dashboard"}
			podMetricsEndpoints: [{port: "metric", path: "/metrics"}]
		}
	},
]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {c},
			if parameter.chartInstall if len(_extras) > 0 {
				name: "chaos-mesh-extras"
				type: "k8s-objects"
				dependsOn: ["chaos-mesh"]
				properties: objects: _extras
			},
		]
		policies: [for p in _install.policies {p}, {
			// The hub alone unless clusters names others: each cluster then runs a Chaos Mesh of its own.
			type: "topology"
			name: "deploy-chaos-mesh"
			properties: clusters: parameter.clusters
		}]
	}
}
