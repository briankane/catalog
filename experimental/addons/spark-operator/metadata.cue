// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	volcano: {
		label: "Gang scheduling with Volcano"
		when:  parameter.chartInstall && parameter.gangScheduling == "volcano"
		example: parameter: gangScheduling: "volcano"
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, and volcano 2.0.0 the first revamped Volcano. A dependency installs first, so the PodGroup CRD is there before
// any application asks for it.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "volcano", version: ">=2.0.0", scenario: "volcano"},
]

crates: spark: lines: v1alpha1: {}

// The CRDs Job never takes the CRDs back, and live SparkApplications would lose the fields an older CRD drops. Minor
// moves keep sparkoperator.k8s.io/v1beta2.
upgrades: {
	version: parameter.version
	chart: {repo: "https://kubeflow.github.io/spark-operator", name: "spark-operator"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
