// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Going back would apply older CRDs, which drop fields live objects use (3.24 stores Connections as v1beta1). A chart
// major is looked at before it is allowed.
upgrades: {
	version: parameter.version
	chart: {repo: "https://open-policy-agent.github.io/gatekeeper/charts", name: "gatekeeper"}
	defaults: {major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
