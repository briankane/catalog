// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	// Applications propagated to members that run KubeVela: the Application CRD copied into the control plane.
	applications: {
		label: "Propagates KubeVela Applications to members"
		when:  parameter.chartInstall && parameter.controlPlane.enabled && parameter.propagateApplications
		example: parameter: propagateApplications: true
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

crates: karmada: lines: v1alpha1: {}

// Karmada upgrades one minor at a time, the latest patch first, and never back (administrator/upgrading). The version
// is Karmada's, the images' tag; the karmada-operator chart has no patch releases, so the rules read the version
// alone.
upgrades: {
	version: parameter.version
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
