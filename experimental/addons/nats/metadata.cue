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

// NATS 2.12 and later take streams a newer server wrote offline after a downgrade, and NATS's 2.15 upgrade guide warns
// against reaching 2.15 from 2.12 or earlier in one move, so the server goes forward a minor at a time. 2.13 was never
// released.
upgrades: {
	version: parameter.version
	chart: {repo: "https://nats-io.github.io/k8s/helm/charts/", name: "nats"}
	defaults: {major: "deny", skipMinor: "deny", downgrade: "deny", patchDowngrade: "deny"}
	allow: [{
		from:   "~2.12.0"
		to:     "~2.14.0"
		reason: "NATS skipped 2.13, so 2.14 is the next minor after 2.12"
	}]
}
