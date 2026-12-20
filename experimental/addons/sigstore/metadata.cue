// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	// An Application lists sigstore-require-signed-images to have its components' pods checked.
	"app-policies": {
		label: "Require Signed Images policy"
		when:  parameter.appPolicy
		example: parameter: appPolicy: true
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

requirements: [{featureGates: ["EnableApplicationScopedPolicies"], scenario: "app-policies"}]

definitions: [{name: "sigstore-require-signed-images", scenario: "app-policies"}]

crates: sigstore: lines: v1alpha1: {}

// The controller image is paired with each chart version, and a new ClusterImagePolicy storage version would need a
// migration: so no major and no downgrade.
upgrades: {
	version: parameter.version
	chart: {repo: "https://sigstore.github.io/helm-charts", name: "policy-controller"}
	defaults: {major: "deny", downgrade: "deny"}
}
