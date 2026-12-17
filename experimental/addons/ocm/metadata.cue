// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: {installWith: "flux", bridge: kubevelaAuthentication: true}}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: {installWith: "argo", bridge: kubevelaAuthentication: true}}
	hub: {label: "With its own OCM hub", when: parameter.chartInstall && parameter.hubInstall, example: parameter: {hubInstall: true, bridge: kubevelaAuthentication: true}}
	"ocm-chart": {
		hidden:    true
		qualifier: "when the addon installs OCM's controllers and the bridge"
		when:      parameter.chartInstall
		example: parameter: {chartInstall: true, bridge: kubevelaAuthentication: true}
	}
}

// KubeVela 1.12's floor. OCM 1.4 supports Kubernetes 1.30 and later, and the bridge's admission policies need 1.30.
requirements: [{kubernetes: ">=1.33.0", scenario: "ocm-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// cluster-proxy moves forward only: its proxy server and agents speak the newer tunnel.
upgrades: {
	version: parameter.version
	chart: {repo: "https://open-cluster-management.io/helm-charts", name: "cluster-proxy"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
