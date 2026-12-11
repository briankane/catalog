// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	operator: {label: "With grafana-operator definitions", when: parameter.operator, example: parameter: operator: true}
	"external-secrets": {
		label: "Admin from External Secrets"
		when:  parameter.secretSource == "external-secrets"
		example: parameter: {secretSource: "external-secrets", secretStore: name: "platform", adminCredentials: key: "grafana/admin"}
	}
	"grafana-chart": {
		hidden:    true
		qualifier: "when the addon installs Grafana"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// The chart's own floor, kubeVersion ^1.25.0-0.
requirements: [{kubernetes: ">=1.25.0", scenario: "grafana-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply), and external-secrets 1.0.0 the first to run External Secrets 2
// (external-secrets.io/v1). grafana-operator 1.0.0 is the first, with the v1alpha1 definitions.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "grafana-operator", version: ">=1.0.0", scenario: "operator"},
	{name: "external-secrets", version: ">=1.0.0", scenario: "external-secrets"},
]

// The chart cuts a major for most Grafana minors, so majors move forward. Going back is refused: Grafana migrates its
// database forward only, and an older one won't start on a newer database.
upgrades: {
	version: parameter.version
	chart: {repo: "https://grafana-community.github.io/helm-charts", name: "grafana"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
