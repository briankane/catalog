// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	// Longhorn 1.13 needs Kubernetes 1.34 (its chart's kubeVersion); 1.12 runs on the 1.33 KubeVela supports.
	"longhorn-1-13-chart": {
		hidden:    true
		qualifier: "when the addon installs Longhorn 1.13"
		when:      parameter.chartInstall && parameter.version =~ "^[~^=v]*1\\.13([.]|$)"
		example: parameter: version: "1.13.1"
	}
}

requirements: [{kubernetes: ">=1.34.0", scenario: "longhorn-1-13-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later; Longhorn's uninstall needs Argo CD 3.3 (PreDelete hooks), which the argo-version check reads at enable.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

crates: longhorn: lines: v1alpha1: {}

// Longhorn upgrades one minor at a time and refuses a downgrade itself (docs deploy/upgrade).
upgrades: {
	version: parameter.version
	chart: {repo: "https://charts.longhorn.io", name: "longhorn"}
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
