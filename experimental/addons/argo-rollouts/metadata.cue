// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"argo-rollouts-chart": {
		hidden:    true
		qualifier: "when the addon installs Argo Rollouts"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// The oldest Kubernetes Argo Rollouts 1.10 is tested on. The definitions alone need nothing of it.
requirements: [{kubernetes: ">=1.32.0", scenario: "argo-rollouts-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// The chart has been on major 2 since 2021, so a new major deserves a look before anyone takes it. Going back would
// apply older CRDs, which drop fields live Rollouts use.
upgrades: {
	version: parameter.version
	chart: {repo: "https://argoproj.github.io/argo-helm", name: "argo-rollouts"}
	defaults: {major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
