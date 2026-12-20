// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	// The manager, its console and the open API, on a PostgreSQL cluster CloudNativePG runs and a Valkey
	// valkey-operator runs, which the cloudnative-pg and valkey addons install.
	managed: {
		label: "Managed: console and preheat"
		when:  parameter.chartInstall && parameter.mode == "managed"
		example: parameter: mode: "managed"
	}
	// The preheat step and trait, which call the manager's open API: the addon's own manager, or with chartInstall
	// false one already running as dragonfly-manager in dragonfly-system.
	preheat: {
		label: "Preheat step and trait"
		when:  parameter.mode == "managed"
		example: parameter: mode: "managed"
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, and cloudnative-pg 1.0.0 and valkey 1.0.0 the first of theirs in this shape.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cloudnative-pg", version: ">=1.0.0", scenario: "managed"},
	{name: "valkey", version: ">=1.0.0", scenario: "managed"},
]

crates: dragonfly: lines: v1alpha1: scenario: "preheat"

// The manager migrates its database forward only, so no downgrade, not even of a patch. Minors may be skipped: the
// chart's values hold across its 1.x minors.
upgrades: {
	version: parameter.version
	chart: {repo: "https://dragonflyoss.github.io/helm-charts", name: "dragonfly"}
	defaults: {major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
