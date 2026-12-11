// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"pod-security": {
		label: "Pod Security Standards policies"
		when:  parameter.chartInstall && parameter.podSecurity.enabled
		example: parameter: podSecurity: enabled: true
	}
	"kyverno-chart": {
		hidden:    true
		qualifier: "when the addon installs Kyverno"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// Kyverno 1.20 supports Kubernetes 1.34 to 1.37. The definitions alone need nothing of it.
requirements: [{kubernetes: ">=1.34.0", scenario: "kyverno-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Going back would apply older CRDs, which drop fields live policies use. A chart major is looked at before it is
// allowed. Kyverno 1.20 (chart 3.10.0) stops running ClusterPolicy and Policy, so crossing it is acknowledged.
upgrades: {
	version: parameter.version
	chart: {repo: "https://kyverno.github.io/kyverno", name: "kyverno"}
	defaults: {major: "deny", downgrade: "deny", patchDowngrade: "deny"}
	breaking: [{
		name:    "legacy-policies"
		from:    "<3.10.0"
		to:      ">=3.10.0"
		message: "Kyverno 1.20 no longer runs ClusterPolicy, Policy, CleanupPolicy, ClusterCleanupPolicy or kyverno.io PolicyExceptions, and refuses writes to them; the chart refuses to install while any exist. Move them to policies.kyverno.io first: https://kyverno.io/docs/guides/migration-to-cel/"
	}]
}
