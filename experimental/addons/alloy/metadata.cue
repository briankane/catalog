// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	events: {label: "Kubernetes events to Loki", when: parameter.chartInstall && parameter.events, example: parameter: events: true}
	"selected-logs": {label: "Logs from selected components", when: parameter.logs.collect == "selected", example: parameter: logs: collect: "selected"}
	traces: {label: "OTLP traces", when: parameter.traces != _|_, example: parameter: traces: url: "tempo.tempo:4317"}
	profiles: {label: "Profiles to Pyroscope", when: parameter.profiles != _|_, example: parameter: profiles: url: "http://pyroscope.pyroscope:4040"}
	"alloy-chart": {
		hidden:    true
		qualifier: "when the addon installs Alloy"
		when:      parameter.chartInstall
		example: parameter: chartInstall: true
	}
}

// The floor the sibling addons hold: Alloy publishes no Kubernetes range, and the chart sets no kubeVersion.
requirements: [{kubernetes: ">=1.25.0", scenario: "alloy-chart"}]

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// Each trait installs where the Alloy it hands work to runs that pipeline, so an app can't ask for what nothing reads.
definitions: [
	{name: "alloy/v1alpha1/pod-logs", scenario: "selected-logs"},
	{name: "alloy/v1alpha1/otlp", scenario: "traces"},
	{name: "alloy/v1alpha1/profiles", scenario: "profiles"},
]

// Minors every few weeks, so any forward move is allowed. Going back is refused: Alloy's log positions and write-ahead
// log on each node are written by the newer release.
upgrades: {
	version: parameter.version
	chart: {repo: "https://grafana.github.io/helm-charts", name: "alloy"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
