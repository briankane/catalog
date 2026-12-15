// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"openbao-provider": {
		label: "OpenBao provider"
		when:  parameter.chartInstall && parameter.providers.openbao != _|_
		example: parameter: providers: openbao: {}
	}
	"azure-provider": {
		label: "Azure Key Vault provider"
		when:  parameter.chartInstall && parameter.providers.azure != _|_
		example: parameter: providers: azure: {}
	}
	"aws-provider": {
		label: "AWS provider"
		when:  parameter.chartInstall && parameter.providers.aws != _|_
		example: parameter: providers: aws: {}
	}
}

// The crate takes the tool's short name, so its definitions' full names fit VelaUX. Its one line is always on, with or
// without the charts.
crates: "secrets-store": lines: v1alpha1: {}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply). The OpenBao provider reads any OpenBao, so it needs no openbao addon.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Upstream tests each minor's upgrade from the one before, and a minor is backward compatible. Going back applies the
// older release's CRDs.
upgrades: {
	version: parameter.version
	chart: {repo: "https://kubernetes-sigs.github.io/secrets-store-csi-driver/charts", name: "secrets-store-csi-driver"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
