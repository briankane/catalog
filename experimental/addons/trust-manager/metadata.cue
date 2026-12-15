// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"trust-manager-chart": {
		hidden:    true
		qualifier: "when the addon installs trust-manager"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply). The chart's webhook certificate is issued by cert-manager, and 3.0.0 is the
// first cert-manager addon in the shape this addon's installers expect. The definitions alone need none of them.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "trust-manager-chart"},
]

// The Bundle CRD goes back with a downgrade, under Bundles written for the newer one.
upgrades: {
	version: parameter.version
	chart: {repo: "https://charts.jetstack.io", name: "trust-manager"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
