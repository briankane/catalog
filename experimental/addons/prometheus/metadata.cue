// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"prometheus-chart": {
		hidden:    true
		qualifier: "when the addon installs Prometheus"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// kube-prometheus-stack's kubeVersion. The definitions alone need nothing of it.
requirements: [{kubernetes: ">=1.25.0", scenario: "prometheus-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// The chart cuts a major most weeks, for CRD and subchart bumps the CRDs Job applies, so any forward move is allowed.
// Going back would apply older CRDs, which drop fields live monitors and rules use.
upgrades: {
	version: parameter.version
	chart: {repo: "https://prometheus-community.github.io/helm-charts", name: "kube-prometheus-stack"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
