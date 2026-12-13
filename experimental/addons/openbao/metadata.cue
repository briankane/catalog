// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"external-secrets": {
		label: "Unseal key from External Secrets"
		when:  parameter.secretSource == "external-secrets"
		example: parameter: {secretSource: "external-secrets", secretStore: name: "platform", unsealKey: key: "openbao/unseal"}
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply), and external-secrets 1.0.0 the first to run External Secrets 2 (external-secrets.io/v1).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "external-secrets", version: ">=1.0.0", scenario: "external-secrets"},
]

// Storage a newer OpenBao wrote isn't promised to read back on an older one, so no move may lower the chart. Each 0.x
// minor is an OpenBao minor, which moves forward.
upgrades: {
	version: parameter.version
	chart: {repo: "https://openbao.github.io/openbao-helm", name: "openbao"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
