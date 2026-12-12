// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	// Carries the Kubernetes floor and the gateway-api dependency: only the charts need either.
	chart: {hidden: true, qualifier: "when the addon installs Istio", when: parameter.chartInstall, example: parameter: chartInstall: true}
	ambient: {
		label:       "Ambient data plane"
		description: "ztunnel and the CNI agent on every node carry the mesh's traffic, with no sidecar in each pod"
		when:        parameter.chartInstall && parameter.dataPlane == "ambient"
		example: parameter: dataPlane: "ambient"
	}
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// Istio 1.31 and 1.32 both support Kubernetes 1.33, KubeVela 1.12's floor, so no older line is picked by the cluster's
// version.
requirements: [{kubernetes: ">=1.33.0", scenario: "chart"}]

// gateway-api applies the Gateway API CRDs that Istio's Gateways, waypoints and routes are; 1.0.0 is its first release.
// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later.
dependencies: [
	{name: "gateway-api", version: ">=1.0.0", scenario: "chart"},
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

crates: istio: lines: v1alpha1: {}

// version is the Istio release. A new minor arrives as a swap with canaryVersion, a skip forwards and its rollback a
// downgrade, which a rule comparing two versions can't tell from a mistake: template.cue holds those rules, reading the
// previous parameters.
upgrades: {
	version: parameter.version
	chart: {repo: "https://blob.istio.io/istio-release/charts", name: "istiod"}
	defaults: {major: "deny"}
}
