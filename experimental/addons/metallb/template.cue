package main

import "strings"

let Registry = [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]
let FRR = parameter.bgpBackend == "frr-k8s"
_release: [if parameter.releaseName != _|_ {parameter.releaseName}, "metallb"][0]

// The chart names its objects after the release, with metallb added unless the release already holds it.
let Fullname = [if strings.Contains(_release, "metallb") {_release}, "\(_release)-metallb"][0]

_install: {
	// Every CRD the chart and its FRR-K8s subchart install, for the owners check to read by name.
	crdNames: [
		for p in ["bfdprofiles", "bgpadvertisements", "bgppeers", "communities", "configurationstates", "ipaddresspools", "l2advertisements", "servicebgpstatuses", "servicel2statuses"] {"\(p).metallb.io"},
		if FRR for p in ["bgpsessionstates", "frrconfigurations", "frrk8sconfigurations", "frrnodestates"] {"\(p).frrk8s.metallb.io"},
	]

	name:      "metallb"
	namespace: parameter.namespace
	chart: {
		source:  "metallb"
		repoURL: "https://metallb.github.io/metallb"
		version: parameter.version
		// The first chart with FRR-K8s as its BGP switch and metrics over HTTPS alone, the values the addon writes.
		minVersion: "0.16.0"
		// The controller writes its CA into the webhook configurations and the conversion webhook, and fills the
		// webhook certificates the chart applies empty, which Argo CD would otherwise put back on each sync.
		ignoreDifferences: [
			{group: "admissionregistration.k8s.io", kind: "ValidatingWebhookConfiguration", jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]},
			{group: "apiextensions.k8s.io", kind: "CustomResourceDefinition", name: "bgppeers.metallb.io", jqPathExpressions: [".spec.conversion.webhook.clientConfig.caBundle"]},
			{kind: "Secret", name: "metallb-webhook-cert", jsonPointers: ["/data"]},
			if FRR {kind: "Secret", name: "frr-k8s-webhook-server-cert", jsonPointers: ["/data"]},
		]
	}
	keepCRDs: parameter.keepCRDs

	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		crds: enabled: *true | _
		// FRR mode, deprecated since 0.16, stays off: FRR-K8s or MetalLB's own BGP.
		frrk8s: enabled: *FRR | _
		if parameter.loadBalancerClass != _|_ {loadBalancerClass: *parameter.loadBalancerClass | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		controller: {
			logLevel: *parameter.logLevel | _
			if Registry != "" {image: repository: *"\(Registry)/metallb/controller" | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		}
		speaker: {
			logLevel: *parameter.logLevel | _
			frr: enabled: *false | _
			if Registry != "" {image: repository: *"\(Registry)/metallb/speaker" | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		}
		prometheus: {
			serviceMonitor: enabled: *parameter.monitoring | _
			prometheusRule: enabled: *parameter.monitoring | _
			// With it the chart names Prometheus's ServiceAccount; the prometheus addon's already reads metrics.
			if parameter.monitoring {rbacPrometheus: *false | _}
		}
		if FRR {
			"frr-k8s": {
				prometheus: serviceMonitor: enabled: *parameter.monitoring | _
				if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
				if Registry != "" || parameter.tolerations != _|_ || parameter.priorityClassName != _|_ {
					frrk8s: {
						if Registry != "" {
							image: repository: *"\(Registry)/metallb/frr-k8s" | _
							frr: image: repository: *"\(Registry)/frrouting/frr" | _
						}
						if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
						if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
					}
				}
			}
		}
	}
}

// The vela installer's release is healthy once the controller, which answers the webhooks, is available.
_chartComponents: [for c in _install.components {
	c
	if c.type == "helmchart" {properties: healthStatus: [{resource: {kind: "Deployment", name: "\(Fullname)-controller"}, condition: type: "Available"}]}
}]

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _chartComponents {c}]
		policies: [
			for p in _install.policies {p},
			{
				type: "topology"
				name: "metallb"
				properties: {
					if parameter.clusters != _|_ if len(parameter.clusters) > 0 {clusters: parameter.clusters}
					// MetalLB with no pool still clears the address another load balancer gave a Service, so it goes
					// to the hub alone unless clusters are named.
					if parameter.clusters == _|_ || len(*parameter.clusters | []) == 0 {clusters: ["local"]}
				}
			},
		]
	}
}
