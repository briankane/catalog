// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	flux: {label: "Installed with Flux", when: parameter.chartInstall && parameter.installWith == "flux", example: parameter: installWith: "flux"}
	argo: {label: "Installed with Argo CD", when: parameter.chartInstall && parameter.installWith == "argo", example: parameter: installWith: "argo"}
	dra: {
		hidden:    true
		qualifier: "with Dynamic Resource Allocation"
		when:      parameter.chartInstall && parameter.allocation == "dra"
		example: parameter: {allocation: "dra", installWith: "argo"}
	}
}

// fluxcd 4.0.0 is the first to run Flux 2.3 or later (HelmRelease v2), argocd 1.0.0 the first to run Argo CD 3.1 or
// later (OCI sources, server-side apply).
dependencies: [
	{name: "fluxcd", version: ">=4.0.0", scenario: "flux"},
	{name: "argocd", version: ">=1.0.0", scenario: "argo"},
]

// NVIDIA numbers its lines by date (25.10, 26.3, 26.7) and supports an upgrade within a line or to the next one, so
// the rules name each pair of neighbouring lines.
upgrades: {
	version: parameter.version
	chart: {repo: "https://helm.ngc.nvidia.com/nvidia", name: "gpu-operator"}
	defaults: {downgrade: "deny", patchDowngrade: "deny", major: "deny", skipMinor: "deny"}
	allow: [{from: "~26.3.0", to: "~26.7.0", reason: "NVIDIA supports upgrades to the next release line"}]
}

// The crate is named for what Applications use, nvidia-gpu/v1alpha1/gpu, short enough for VelaUX's type names. Its one
// line is always on, with the chart or without it.
crates: "nvidia-gpu": lines: v1alpha1: {}
