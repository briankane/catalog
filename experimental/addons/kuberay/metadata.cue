// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	volcano: {
		label: "Gang scheduling with Volcano"
		when:  parameter.chartInstall && parameter.batchScheduler == "volcano"
		example: parameter: batchScheduler: "volcano"
	}
	webhooks: {
		label: "Admission webhooks"
		when:  parameter.chartInstall && parameter.webhooks
		example: parameter: webhooks: true
	}
	// Carries the Kubernetes floor: only the chart needs it.
	"kuberay-chart": {
		hidden:    true
		qualifier: "when the addon installs KubeRay"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// KubeRay publishes no Kubernetes support matrix: 1.33 is KubeVela 1.12's own floor.
requirements: [{kubernetes: ">=1.33.0", scenario: "kuberay-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, volcano 2.0.0 the first on Volcano 1.14 or later, which KubeRay's subgroup policies need, and cert-manager
// 3.0.0 the first in the revamped shape. A dependency installs first, so the operator finds its CRDs as it starts.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "volcano", version: ">=2.0.0", scenario: "volcano"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "webhooks"},
]

crates: kuberay: lines: v1alpha1: {}

// The CRDs Job applies the version's CRDs on every upgrade, and the operator moves with them, so any forward move is
// allowed, minors skipped included, as KubeRay's upgrade guide asks only CRDs first. Going back would apply older CRDs,
// which drop fields live Ray clusters use.
upgrades: {
	version: parameter.version
	chart: {repo: "https://ray-project.github.io/kuberay-helm", name: "kuberay-operator"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
