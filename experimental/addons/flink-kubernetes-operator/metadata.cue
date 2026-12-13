// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	webhook: {
		label: "Admission webhook with cert-manager"
		when:  parameter.chartInstall && parameter.createWebhook
		example: parameter: createWebhook: true
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply). The webhook's certificate comes from cert-manager, whose 3.0.0 is the first
// installed from the chart with upgrades between versions.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "webhook"},
]

// The crate's name is the tool's, flink, as the addon's would run past the 31 characters VelaUX takes for a type
// (flink-kubernetes-operator/v1alpha1/session-job). Its one line installs with every install.
crates: flink: lines: v1alpha1: {}

// 1.4.0's flink-cluster, kept for the Applications that use it.
definitions: [{name: "flink-cluster"}]

// Apache publishes each release's chart in a repository of its own, so there is no chart index to list. A downgrade
// would put older CRDs under objects a newer operator wrote, and a major would bring the CRDs' next API.
upgrades: {
	version: parameter.version
	defaults: {downgrade: "deny", patchDowngrade: "deny", major: "deny"}
}
