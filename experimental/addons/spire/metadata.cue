// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: {trustDomain: "prod.example.com", installWith: "flux"}}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: {trustDomain: "prod.example.com", installWith: "argo"}}
	// The datastore as a PostgreSQL cluster CloudNativePG runs, whose operator and CRDs the cloudnative-pg addon installs.
	cloudnativepg: {
		label: "Datastore on CloudNativePG"
		when:  parameter.chartInstall && parameter.datastore == "cloudnativePG"
		example: parameter: {trustDomain: "prod.example.com", datastore: "cloudnativePG"}
	}
	// SPIRE's CA signed by a cert-manager issuer, through the CertificateRequests cert-manager answers.
	"cert-manager-ca": {
		label: "CA signed by cert-manager"
		when:  parameter.chartInstall && parameter.upstreamAuthority == "certManager"
		example: parameter: {trustDomain: "prod.example.com", upstreamAuthority: "certManager", certManager: issuer: "platform-ca"}
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, cloudnative-pg 1.0.0 and cert-manager 3.0.0 the first of theirs in this shape.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cloudnative-pg", version: ">=1.0.0", scenario: "cloudnativepg"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "cert-manager-ca"},
]

crates: spire: lines: v1alpha1: {}

// The chart supports upgrading one minor at a time (its README's "Version support"), and SPIRE's datastore migrates
// forward only: so no skipped minor and no downgrade.
upgrades: {
	version: parameter.version
	chart: {repo: "https://spiffe.github.io/helm-charts-hardened", name: "spire"}
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
