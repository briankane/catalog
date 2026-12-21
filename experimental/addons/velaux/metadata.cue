// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// The rules compare the addon's own version, not the chart's: the 1.x addon records no chart version, so rules on one
// would never see an upgrade from it. VelaUX migrates its datastore forward only, so no move goes back.
upgrades: {
	defaults: {major: "deny", downgrade: "deny", patchDowngrade: "deny"}
	allow: [{from: "<2.0.0", to: "~2.0.0", reason: "2.0.0 takes over the 1.x addon's VelaUX in place, with its records"}]
	breaking: [{
		name:    "impersonation-default"
		from:    "<2.0.0"
		to:      ">=2.0.0"
		message: "enableImpersonation now defaults to true: VelaUX acts as each signed-in user, so their own Kubernetes RBAC applies and someone with no grants sees less than before. Set enableImpersonation=false to keep VelaUX acting as itself, bound to cluster-admin"
	}, {
		name:    "legacy-rbac"
		from:    "<2.0.0"
		to:      ">=2.0.0"
		message: "the ClusterRoleBinding clustergateway:kubevela:ux, which bound the group kubevela:ux and VelaUX's ServiceAccount to cluster-admin, and the long-lived token Secret kubevela-ux-token are removed. Anything else using that token or acting in that group loses its access"
	}]
}
