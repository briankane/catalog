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

crates: metallb: lines: v1alpha1: {}

// The CRDs are in the chart's templates/, so Helm upgrades them with MetalLB on every installer, and the addon pins the
// BGP backend, so 0.16's switch to FRR-K8s as the default catches no one: any forward move is allowed, minors skipped
// included. Going back would apply older CRDs, dropping fields live pools and advertisements use.
upgrades: {
	version: parameter.version
	chart: {repo: "https://metallb.github.io/metallb", name: "metallb"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
