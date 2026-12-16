// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"cert-manager": {
		label: "Certificates from cert-manager"
		when:  parameter.chartInstall && parameter.certManager
		example: parameter: certManager: true
	}
	// Carries the Kubernetes floor: only the chart needs it.
	"chaos-mesh-chart": {
		hidden:    true
		qualifier: "when the addon installs Chaos Mesh"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// Chaos Mesh 2.8 supports Kubernetes 1.30 and later; 1.33 is KubeVela 1.12's own floor.
requirements: [{kubernetes: ">=1.33.0", scenario: "chaos-mesh-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, and cert-manager 3.0.0 the first in the revamped shape. A dependency installs first, so the chart finds
// cert-manager's CRDs as it renders its Certificates.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "cert-manager", version: ">=3.0.0", scenario: "cert-manager"},
]

// The CRDs Job applies the version's CRDs on every upgrade, and the chart moves with them. Chaos Mesh tests upgrades a
// minor at a time, and going back would apply older CRDs under live experiments and Schedules.
upgrades: {
	version: parameter.version
	chart: {repo: "https://charts.chaos-mesh.org", name: "chaos-mesh"}
	defaults: {major: "deny", skipMinor: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
