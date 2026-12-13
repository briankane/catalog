// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// VelaUX writes Dex's config and signs in through it. fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease
// v2), argocd 1.0.0 the first to run Argo CD 3.1 or later.
dependencies: [
	{name: "velaux"},
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Dex on Kubernetes storage has no schema migrations, and an older Dex ignores the CRDs a newer one adds, so any move
// is allowed.
upgrades: {
	version: parameter.version
	chart: {repo: "https://charts.dexidp.io", name: "dex"}
}
