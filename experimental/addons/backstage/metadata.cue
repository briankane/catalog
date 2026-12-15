// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && !parameter.pluginOnly && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && !parameter.pluginOnly && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"cloudnative-pg": {
		label: "With a CloudNativePG database"
		when:  parameter.chartInstall && !parameter.pluginOnly && parameter.database == "cloudnativePG"
		example: parameter: database: "cloudnativePG"
	}
	"backstage-chart": {
		hidden:    true
		qualifier: "when the addon installs Backstage"
		when:      parameter.chartInstall && !parameter.pluginOnly
		example: parameter: chartInstall: true
	}
}

// KubeVela 1.12's own floor: Backstage is a Node app and publishes none. The connector and the traits alone need
// nothing of it.
requirements: [{kubernetes: ">=1.33.0", scenario: "backstage-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, and cloudnative-pg 1.0.0 the first with the cluster definition the addon makes its database with.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cloudnative-pg", version: ">=1.0.0", scenario: "cloudnative-pg"},
]

// The traits, installed whatever runs: the connector reads them with or without Backstage beside it.
definitions: [{name: "backstage"}, {name: "backstage-location"}]

// Backstage's database migrations only go forward, so a chart, and the image it pins, never goes back.
upgrades: {
	version: parameter.version
	chart: {repo: "https://backstage.github.io/charts", name: "backstage"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
