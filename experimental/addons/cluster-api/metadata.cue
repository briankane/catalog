// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	// The operator and its providers, which cert-manager's certificates serve the webhooks of.
	operator: {
		hidden:    true
		qualifier: "when the addon installs Cluster API"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
	docker: {
		label: "Docker provider, development only"
		when:  parameter.chartInstall && parameter.infrastructure.docker
		example: parameter: infrastructure: docker: true
	}
	aws: {
		label: "AWS provider"
		when:  parameter.chartInstall && parameter.infrastructure.aws.enabled
		example: parameter: infrastructure: aws: enabled: true
	}
	azure: {
		label: "Azure provider"
		when:  parameter.chartInstall && parameter.infrastructure.azure.enabled
		example: parameter: infrastructure: azure: enabled: true
	}
	gcp: {
		label: "Google Cloud provider"
		when:  parameter.chartInstall && parameter.infrastructure.gcp.enabled
		example: parameter: infrastructure: gcp: enabled: true
	}
	k3s: {
		label: "k3s bootstrap and control plane"
		when:  parameter.chartInstall && parameter.bootstrap.k3s.enabled
		example: parameter: bootstrap: k3s: enabled: true
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, and cert-manager 3.0.0 the first in the revamped shape. The operator's and every provider's webhooks take
// their certificates from cert-manager, so it installs first.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "operator"},
]

crates: "cluster-api": lines: v1alpha1: {}

// capiVersion is what an upgrade moves: the core, kubeadm and Docker providers. Cluster API supports no downgrade,
// and upgrades a minor at a time. 1.16 stops serving v1beta1, which every cloud provider here still declares.
upgrades: {
	version: parameter.capiVersion
	defaults: {major: "deny", skipMinor: "deny", downgrade: "deny", patchDowngrade: "deny"}
	breaking: [{
		name:    "capi-1-16-contract"
		from:    "<1.16.0"
		to:      ">=1.16.0"
		message: "Cluster API 1.16 stops serving v1beta1. Check that every infrastructure, bootstrap and control plane provider you run declares the v1beta2 contract first: the AWS, Azure, Google Cloud and k3s providers this addon offers did not when it was released"
	}]
}
