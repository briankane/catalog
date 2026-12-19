// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	// The drivers take snapshots through the one snapshot controller each cluster runs, which the snapshot-controller
	// addon installs unless the cluster has its own.
	snapshots: {
		label: "Snapshot controller from the snapshot-controller addon"
		when:  parameter.chartInstall && parameter.snapshots && parameter.snapshotController == "addon"
		example: parameter: {snapshots: true, snapshotController: "addon"}
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later, and snapshot-controller 1.0.0 the first of its addon.
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
	{name: "snapshot-controller", version: ">=1.0.0", scenario: "snapshots"},
]

crates: "rook-ceph": lines: v1alpha1: {}

// Rook upgrades one minor at a time and never back (Documentation/Upgrade/rook-upgrade.md), and each minor needs the
// ceph-csi-drivers chart it was tested with, which comes with an addon release: so this addon moves within 1.21.
upgrades: {
	version: parameter.version
	chart: {repo: "https://charts.rook.io/release", name: "rook-ceph"}
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
