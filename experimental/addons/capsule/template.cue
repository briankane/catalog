package main

import "strings"

let Own = parameter.certificates == "capsule"

// Pod placement, for the controllers, the hook Jobs and the proxy alike: the chart passes the top-level keys to both
// controllers, and each of the others reads its own.
_placement: {
	if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
	if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
	if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
	if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
}

_images: {
	if parameter.imageRegistry != _|_ {image: registry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
	if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
}

_capsule: {
	// The chart's hook applies the CRDs, server-side, on every install and upgrade.
	crds: install: true
	// The addon's parameters are the CapsuleConfiguration the chart renders.
	manager: options: createConfiguration: true

	replicaCount: *parameter.replicas | _
	podDisruptionBudget: enabled: *parameter.highAvailability | _
	// The chart refuses both on: exactly one owns the TLS Secret and the caBundles.
	certManager: generateCertificates: *!Own | _
	tls: {
		enableController: *Own | _
		create:           *Own | _
	}
	manager: {
		options: {
			users: *parameter.users | _
			administrators: *[if parameter.administrators != _|_ for a in parameter.administrators {a}] | _
			forceTenantPrefix:       *parameter.forceTenantPrefix | _
			protectedNamespaceRegex: *parameter.protectedNamespaceRegex | _
		}
		if parameter.imageRegistry != _|_ {image: registry: _images.image.registry}
		if parameter.resources != _|_ {resources: *parameter.resources | _}
	}
	_placement
	if parameter.imagePullSecrets != _|_ {imagePullSecrets: _images.imagePullSecrets}
	if len(_placement) > 0 || len(_images) > 0 {
		global: jobs: kubectl: _placement & _images
	}
	monitoring: serviceMonitor: enabled: *parameter.monitoring | _
	proxy: {
		enabled: *parameter.proxy.enabled | _
		if parameter.proxy.enabled {
			options: generateCertificates:     *Own | _
			certManager: generateCertificates: *!Own | _
			service: type:                     *parameter.proxy.serviceType | _
			if parameter.proxy.ingressHost != _|_ {
				ingress: {
					enabled: *true | _
					if parameter.proxy.ingressClassName != _|_ {className: *parameter.proxy.ingressClassName | _}
					hosts: *[{host: parameter.proxy.ingressHost, paths: ["/"]}] | _
				}
			}
			if parameter.monitoring {serviceMonitor: enabled: *true | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			_placement
			_images
		}
	}
}

if parameter.highAvailability if parameter.replicas < 2 {
	_refuse: "highAvailability needs replicas of 2 or more: with one replica, each PodDisruptionBudget would block every node drain": true & false
}

_install: {
	// The CRDs the chart's hook applies, for the owners check to read by name.
	crdNames: [for p in [
		"capsuleconfigurations",
		"customquotas",
		"globalcustomquotas",
		"globalproxysettings",
		"globalresourcequotas",
		"globaltenantresources",
		"proxysettings",
		"quantityledgers",
		"resourcepoolclaims",
		"resourcepools",
		"rulestatuses",
		"tenantowners",
		"tenantresources",
		"tenants",
	] {"\(p).capsule.clastix.io"}]

	name:      "capsule"
	namespace: "capsule-system"
	chart: {
		source:  "capsule"
		repoURL: "https://projectcapsule.github.io/charts"
		version: parameter.version
		// The first chart whose Tenant takes rules[].quota and rules[].enforce.workloads.registries as the definitions
		// write them.
		minVersion: "0.16.0"
	}
	// Helm creates the chart's crds/ on the first install, ahead of the CapsuleConfiguration it renders: it maps every
	// object before any hook runs. The chart's pre-upgrade hook then applies them on every upgrade, which crds/ alone
	// never does.
	values: _capsule
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-capsule"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
