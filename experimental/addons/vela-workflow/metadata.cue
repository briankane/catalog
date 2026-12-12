// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	"event-listener": {
		label: "Wakes runs on kube-trigger events"
		when:  parameter.chartInstall && parameter.watchEventListeners
		example: parameter: watchEventListeners: true
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later. kube-trigger brings the EventListener CRD the controller watches with watchEventListeners: without it the
// controller can't start.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "kube-trigger", version: ">=1.0.0", scenario: "event-listener"},
]

// The CRDs Job applies one release's CRDs, and going back would drop fields live WorkflowRuns use.
upgrades: {
	version: parameter.version
	chart: {repo: "https://kubevela.github.io/charts", name: "vela-workflow"}
	defaults: {downgrade: "deny", patchDowngrade: "deny"}
}
