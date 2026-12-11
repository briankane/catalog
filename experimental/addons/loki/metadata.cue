// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	rules: {label: "With LogQL alert rules", when: parameter.rules, example: parameter: rules: true}
	"loki-chart": {
		hidden:    true
		qualifier: "when the addon installs Loki"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// The chart's own floor, kubeVersion >=1.25.0-0.
requirements: [{kubernetes: ">=1.25.0", scenario: "loki-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

crates: loki: lines: v1alpha1: scenario: "rules"

// The chart cuts a major every few weeks, so majors move forward. Going back is refused: Loki's index and write-ahead
// log only move forward.
upgrades: {
	version: parameter.version
	chart: {repo: "https://grafana-community.github.io/helm-charts", name: "loki"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
