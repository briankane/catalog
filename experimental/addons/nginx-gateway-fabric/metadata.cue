// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	chart: {hidden: true, qualifier: "when the addon installs NGINX Gateway Fabric", when: parameter.chartInstall, example: parameter: chartInstall: true}
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// gateway-api applies the Gateway API CRDs NGINX Gateway Fabric serves, and holds the Gateway and route definitions this
// addon's traits attach to; 1.0.0 is its first release. fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease
// v2), argocd 1.0.0 the first to run Argo CD 3.1 or later (OCI sources, server-side apply).
dependencies: [
	{name: "gateway-api", version: ">=1.0.0", scenario: "chart"},
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// The definitions for NGINX Gateway Fabric's policies and filters, under the short crate name nginx, with or without the
// chart.
crates: nginx: lines: v1alpha1: {}

// The CRDs Job applies the version's CRDs on every upgrade and never takes them back, so going back is refused: live
// policies would meet an older schema. The chart is in an OCI registry, which can't be listed, so skipping minors can't be
// judged and is allowed.
upgrades: {
	version: parameter.version
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
