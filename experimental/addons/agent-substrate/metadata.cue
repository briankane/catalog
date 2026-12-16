// What installs when. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"cloudnative-pg-database": {
		label: "Database from CloudNativePG"
		when:  parameter.chartInstall && parameter.database.provider == "cloudnative-pg"
		example: {}
	}
	"bundled-storage": {
		label: "Bundled RustFS for snapshots (for trying it)"
		when:  parameter.chartInstall && parameter.objectStore == "bundled"
		example: {}
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2, OCI sources), argocd 1.0.0 the first to run
// Argo CD 3.1 or later (OCI sources, server-side apply). cloudnative-pg 1.0.0 is the first whose cluster takes setup
// SQL and sign-in roles.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cloudnative-pg", version: ">=1.0.0", scenario: "cloudnative-pg-database"},
]

// The worker-pool and sandbox-config components. The charts come from an OCI repository, which can't be listed, so
// the addon has no upgrade rules.
crates: "agent-substrate": lines: v1alpha1: {}
