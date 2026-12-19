// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// A new chart major comes in through an addon release, once the values the addon sets are checked against it. The
// snapshot APIs are served at one version, so a downgrade within a major is the chart's own business.
upgrades: {
	version: parameter.version
	chart: {repo: "https://piraeus.io/helm-charts", name: "snapshot-controller"}
	defaults: {major: "deny", downgrade: "deny"}
}
