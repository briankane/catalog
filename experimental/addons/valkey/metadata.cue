// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

crates: valkey: lines: v1alpha1: {}

// On 0.x each operator minor can break: one at a time, each an addon release carrying its CRDs, and never back, which
// would apply older CRDs under live objects.
upgrades: {
	version: parameter.version
	chart: {repo: "https://hyperspike.github.io/valkey-operator", name: "valkey-operator"}
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
