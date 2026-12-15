package main

import "strings"

let SecretTargets = *parameter.secretTargets | []

_install: {
	// The CRD the chart installs, for the owners check to read by name.
	crdNames: ["bundles.trust.cert-manager.io"]

	name:      "trust-manager"
	namespace: parameter.namespace
	chart: {
		source:  "trust-manager"
		repoURL: "https://charts.jetstack.io"
		version: parameter.version
		// The first chart whose public CA package leaves out the compromised eMudhra roots.
		minVersion: "v0.26.0"
		// cainjector writes the webhook's CA from the cert-manager Secret: Argo CD must leave it.
		ignoreDifferences: [{
			group: "admissionregistration.k8s.io"
			kind:  "ValidatingWebhookConfiguration"
			name:  "trust-manager"
			jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]
		}]
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// The chart ships its CRD in templates/, so an upgrade updates it; keep leaves it on uninstall.
		crds: {enabled: *true | _, keep: *parameter.keepCRDs | _}
		app: {
			trust: namespace: *parameter.trustNamespace | _
			// A certificate Helm makes is new on every render, which Argo CD never settles and every upgrade rotates.
			webhook: tls: helmCert: enabled:           *false | _
			metrics: service: servicemonitor: enabled: *parameter.monitoring | _
		}
		defaultPackage: enabled: *parameter.defaultCAs | _
		secretTargets: {
			enabled: *(len(SecretTargets) > 0) | _
			if len(SecretTargets) > 0 {authorizedSecrets: *SecretTargets | _}
		}
		replicaCount: *parameter.replicas | _
		podDisruptionBudget: enabled: *parameter.highAvailability | _
		if parameter.resources != _|_ {resources: *parameter.resources | _}
		if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		if parameter.imageRegistry != _|_ {imageRegistry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
	}
	// Concrete, so it meets the shared default without a second one.
	keepCRDs: [if parameter.values.crds.keep != _|_ {parameter.values.crds.keep}, parameter.keepCRDs][0]
}

if parameter.highAvailability if parameter.replicas < 2 {
	_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one replica blocks every node drain": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			// Every cluster, or those clusters names: a Bundle is synced only where trust-manager runs.
			type: "topology"
			name: "trust-manager-clusters"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
