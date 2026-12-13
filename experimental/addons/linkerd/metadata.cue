// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	// Carries the dependencies only the charts need.
	chart: {hidden: true, qualifier: "when the addon installs Linkerd", when: parameter.chartInstall, example: parameter: chartInstall: true}
	"external-secrets": {
		label: "Trust anchor from External Secrets"
		when:  parameter.chartInstall && parameter.secretSource == "external-secrets"
		example: parameter: {secretSource: "external-secrets", secretStore: name: "platform", trustAnchor: {certificate: key: "linkerd/trust-anchor", privateKey: key: "linkerd/trust-anchor"}}
	}
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// cert-manager 3.0.0 issues the identity issuer and the webhooks' certificates; gateway-api 1.0.0 owns the Gateway API
// CRDs Linkerd's mesh routes are. fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0
// the first to run Argo CD 3.1 or later, and external-secrets 1.0.0 the first to run External Secrets 2
// (external-secrets.io/v1).
dependencies: [
	{name: "cert-manager", version: ">=3.0.0", scenario: "chart"},
	{name: "gateway-api", version: ">=1.0.0", scenario: "chart"},
	{name: "external-secrets", version: ">=1.0.0", scenario: "external-secrets"},
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

crates: linkerd: lines: v1alpha1: {}

// Edge releases upgrade in place, a new year included. A lower chart may not read what a newer one stored in its CRDs.
upgrades: {
	version: parameter.version
	chart: {repo: "https://helm.linkerd.io/edge", name: "linkerd-control-plane"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
