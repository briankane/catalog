// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	backups: {label: "With backups to object storage", when: parameter.backups, example: parameter: backups: true}
	"backups-chart": {
		hidden:    true
		qualifier: "when the addon installs the Barman Cloud Plugin"
		when:      parameter.chartInstall && parameter.backups
		example: parameter: backups: true
	}
	"cloudnative-pg-chart": {
		hidden:    true
		qualifier: "when the addon installs CloudNativePG"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// CloudNativePG 1.31 is tested on Kubernetes 1.33 and supported from 1.35. The definitions alone need nothing of it.
requirements: [{kubernetes: ">=1.33.0", scenario: "cloudnative-pg-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (server-side apply, which CloudNativePG's largest CRDs need). The Barman Cloud Plugin's chart issues its
// certificates with cert-manager, and 3.0.0 is the first in the shape this addon's installers expect.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "backups-chart"},
]

// The object-store component, for the Barman Cloud Plugin's ObjectStore, installed with backups.
crates: "barman-cloud": lines: v1alpha1: scenario: "backups"

// CloudNativePG asks for each minor in turn, and every operator upgrade rolls the Postgres clusters, so a move skips
// no minor and never goes back.
upgrades: {
	version: parameter.version
	chart: {repo: "https://cloudnative-pg.io/charts", name: "cloudnative-pg"}
	defaults: {skipMinor: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
