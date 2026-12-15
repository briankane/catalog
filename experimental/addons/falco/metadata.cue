// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"external-secrets": {
		label: "UI login from External Secrets"
		when:  parameter.chartInstall && parameter.alerts.enabled && parameter.ui.enabled && parameter.secretSource == "external-secrets"
		example: parameter: {ui: enabled: true, secretSource: "external-secrets", secretStore: name: "platform", uiLogin: key: "falco/ui-login"}
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, and external-secrets 1.0.0 the first to run External Secrets 2 (external-secrets.io/v1).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "external-secrets", version: ">=1.0.0", scenario: "external-secrets"},
]

// The operator's API is v1alpha1 and each 0.x minor may change it, with a migration chapter for each pair, so the
// operator moves a minor at a time. Going back would put older CRDs under live resources.
upgrades: {
	version: parameter.version
	chart: {repo: "https://falcosecurity.github.io/charts", name: "falco-operator"}
	defaults: {major: "deny", skipMinor: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
