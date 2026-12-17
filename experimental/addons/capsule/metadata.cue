// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"cert-manager": {
		label: "Certificates from cert-manager"
		when:  parameter.chartInstall && parameter.certificates == "cert-manager"
		example: parameter: certificates: "cert-manager"
	}
	proxy: {
		label: "Capsule Proxy"
		when:  parameter.chartInstall && parameter.proxy.enabled
		example: parameter: proxy: enabled: true
	}
	"capsule-chart": {
		hidden:    true
		qualifier: "when the addon installs Capsule"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// Capsule tests Kubernetes 1.34 to 1.37 and fixes 1.33 paths on purpose; KubeVela 1.12 needs 1.33. The definitions
// alone need nothing of it.
requirements: [{kubernetes: ">=1.33.0", scenario: "capsule-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, cert-manager 3.0.0 the first in the revamped shape.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "cert-manager"},
]

// Going back would apply older CRDs, which drop fields live tenants use. On 0.x a minor can break, so each is taken
// one at a time. Capsule 0.16 reshaped the Tenant's rules, so arriving at it from an older chart is acknowledged.
upgrades: {
	version: parameter.version
	chart: {repo: "https://projectcapsule.github.io/charts", name: "capsule"}
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
	breaking: [{
		name:    "tenant-rules"
		from:    "<0.16.0"
		to:      ">=0.16.0"
		message: "Capsule 0.16 consolidates the Tenant's admission rules: move nested workload and service conditions in each Tenant's rules first. https://github.com/projectcapsule/capsule/releases/tag/v0.16.0"
	}]
}
