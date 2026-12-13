package main

import "strings"

_install: {
	// The CRD the chart installs, for the owners check to read by name.
	crdNames: ["sealedsecrets.bitnami.com"]

	name:      "sealed-secrets"
	namespace: parameter.namespace
	chart: {
		source:  "sealed-secrets"
		repoURL: "https://bitnami.github.io/sealed-secrets"
		version: parameter.version
		// The first chart with metrics.prometheusRule, which monitoring turns on.
		minVersion: "2.19.0"
		majors: [2]
	}
	// The chart's crds/ never installs: the CRDs Job applies the CRD from the chart's own tag on every installer.
	keepCRDs: true
	crdJob: urls: ["\(strings.TrimSuffix(parameter.crdsURL, "/"))/helm-v\(parameter.version)/helm/sealed-secrets/crds/bitnami.com_sealedsecrets.yaml"]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// kubeseal looks for a Service of this name by default, so it needs no flags.
		fullnameOverride: *"sealed-secrets-controller" | _
		// The SealedSecret's Synced condition and observedGeneration, which the secret component's health reads.
		updateStatus:   *true | _
		keyrenewperiod: *"\(parameter.keyRenewPeriod)" | _
		metrics: {
			serviceMonitor: enabled: *parameter.monitoring | _
			prometheusRule: enabled: *parameter.monitoring | _
		}
		resources: *[if parameter.resources != _|_ {parameter.resources}, {requests: {cpu: "10m", memory: "64Mi"}, limits: memory: "256Mi"}][0] | _
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if parameter.imageRegistry != _|_ || parameter.imagePullSecrets != _|_ {
			image: {
				if parameter.imageRegistry != _|_ {registry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
				if parameter.imagePullSecrets != _|_ {pullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
			}
		}
	}
}

_installNames: [for c in _install.components {c.name}]

// The chart deploys where sealed-secrets-clusters places it, and the tree rule on the hub.
_install: {
	topologies: ["sealed-secrets-clusters"]
	deploySteps: [if len(_installNames) > 0 {
		name: "deploy"
		type: "deploy"
		properties: policies: ["sealed-secrets-clusters", "sealed-secrets-chart"]
	}, {
		name: "deploy-hub"
		type: "deploy"
		properties: policies: ["sealed-secrets-hub", "sealed-secrets-tree"]
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, _topology]
		policies: [for p in _install.policies {p}, {
			// Every cluster, or those clusters names: a SealedSecret unseals only where a controller runs.
			type: "topology"
			name: "sealed-secrets-clusters"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}, {
			// VelaUX reads the resource tree rules on the hub, wherever the controller runs.
			type: "topology"
			name: "sealed-secrets-hub"
			properties: clusters: ["local"]
		}, if len(_installNames) > 0 {
			type: "override"
			name: "sealed-secrets-chart"
			properties: selector: _installNames
		}, {
			type: "override"
			name: "sealed-secrets-tree"
			properties: selector: [_topology.name]
		}]
		// The shared install's steps around these deploy steps; with no chart, the hub's alone.
		workflow: steps: _install.steps
	}
}
