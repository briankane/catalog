// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"kagent-0": {
		label: "kagent 0.10"
		when:  parameter.line == "0.10"
		example: parameter: line: "0.10"
	}
	"kagent-1": {
		label: "kagent 1.x on Agent Substrate"
		when:  parameter.line == "1.x"
		example: parameter: line: "1.x"
	}
	"kagent-1-chart": {
		hidden:    true
		qualifier: "when the addon installs kagent 1.x"
		when:      parameter.chartInstall && parameter.line == "1.x"
		example: parameter: {chartInstall: true, line: "1.x"}
	}
}

// kagent 1.x runs its agents on Agent Substrate, whose pod certificates need Kubernetes 1.35 or later (with feature
// gates set by hand below 1.37). The definitions alone need neither.
requirements: [{kubernetes: ">=1.35.0", scenario: "kagent-1-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply). agent-substrate 1.0.0 installs the Substrate 1.0 that kagent 1.0 pairs with.
// cloudnative-pg 1.0.0 is the first whose cluster takes setup SQL and sign-in roles. It comes with line 1.x's chart
// even for an external database: a scenario reads only what every line declares.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "agent-substrate", version: ">=1.0.0", scenario: "kagent-1-chart"},
	{name: "cloudnative-pg", version: ">=1.0.0", scenario: "kagent-1-chart"},
]

// Lines version our definitions' contract, not kagent's: v1alpha1 for kagent 0.10's kagent.dev API, v2alpha1 for
// kagent 1.x's api.kagent.dev.
crates: kagent: lines: {
	v1alpha1: scenario: "kagent-0"
	v2alpha1: scenario: "kagent-1"
}
