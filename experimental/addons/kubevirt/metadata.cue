// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: {
	// Carries KubeVirt's own Kubernetes floor, so installOperators=false still installs the definitions on 1.33.
	operators: {
		hidden:    true
		qualifier: "when the addon installs KubeVirt"
		when:      parameter.installOperators
		example: parameter: installOperators: true
	}
	cdi: {
		label: "Containerized Data Importer"
		when:  parameter.installOperators && parameter.cdi
		example: parameter: {installOperators: true, cdi: true}
	}
	emulation: {
		label: "Software emulation"
		when:  parameter.installOperators && parameter.emulation
		example: parameter: {installOperators: true, emulation: true}
	}
}

// KubeVirt supports the three newest Kubernetes releases when it ships: 1.34 to 1.36 for 1.9.
requirements: [{kubernetes: ">=1.34.0", scenario: "operators"}]

// KubeVirt upgrades one minor at a time and never goes back.
upgrades: {
	version: parameter.version
	defaults: {skipMinor: "deny", major: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
