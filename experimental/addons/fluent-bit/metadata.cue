// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"team-pipelines": {label: "Team pipelines", when: parameter.teamPipelines, example: parameter: teamPipelines: true}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// A team's pipeline and the logs trait need the namespaced FluentBitConfigs the agent reads only with team pipelines on.
crates: "fluent-bit": lines: v1alpha1: scenario: "team-pipelines"

// The Fluent Operator chart is one major: 4.x, whose CRDs come from the operator's own tag.
upgrades: {
	version: parameter.version
	chart: {repo: "https://fluent.github.io/helm-charts", name: "fluent-operator"}
	defaults: {major: "deny", downgrade: "deny"}
}
