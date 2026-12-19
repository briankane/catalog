// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	// The backend's credentials synced from a secret store, whose operator and CRDs the external-secrets addon installs.
	"external-secrets": {
		label: "Backend credentials from External Secrets"
		when:  parameter.chartInstall && parameter.backend != _|_ && parameter.secretSource == "external-secrets"
		example: parameter: {
			backend: {server: "api.armosec.io", credentials: key: "kubescape/backend"}
			secretSource: "external-secrets"
			secretStore: name: "platform"
		}
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, external-secrets 1.0.0 the first to serve external-secrets.io/v1.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "external-secrets", version: ">=1.0.0", scenario: "external-secrets"},
]

crates: kubescape: lines: v1alpha1: {}

// The chart moves a minor about monthly and upstream's own upgrader goes straight to the newest, so a skipped minor is
// allowed. The storage's schema migrates forward only, so no downgrade.
upgrades: {
	version: parameter.version
	chart: {repo: "https://kubescape.github.io/helm-charts", name: "kubescape-operator"}
	defaults: {major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
