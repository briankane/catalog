// What installs when, and how upgrades may move. Read by the planner, VelaUX and the docs.
scenarios: operators: {
	hidden:    true
	qualifier: "when the addon installs the operators"
	when:      parameter.installOperator
	example: parameter: installOperator: true
}

// Both operators' webhooks take their certificates from cert-manager; any released cert-manager addon issues them.
dependencies: [{name: "cert-manager", version: ">=2.2.0", scenario: "operators"}]

crates: "rabbitmq-operator": lines: v1alpha1: {}

// One operator pair per addon minor, upgrading one minor at a time and never back: every RabbitMQ cluster restarts
// once on each operator upgrade, and the CRDs only move forward.
upgrades: {
	version: parameter.version
	defaults: {skipMinor: "deny", downgrade: "deny", patchDowngrade: "deny"}
}
