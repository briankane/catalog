// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"grafana-operator-chart": {
		hidden:    true
		qualifier: "when the addon installs grafana-operator"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// grafana-operator's chart names no floor: 1.25, the grafana addon's, which it runs beside. The definitions alone need
// nothing of it.
requirements: [{kubernetes: ">=1.25.0", scenario: "grafana-operator-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// The CRDs upgrade with the chart, so any forward move within major 5 is allowed. Going back would apply older CRDs,
// which drop fields live dashboards and data sources use.
upgrades: {
	version: parameter.version
	chart: {repo: "https://grafana.github.io/helm-charts", name: "grafana-operator"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
