package main

_install: {
	name: "clickhouse"
	// Fixed, so the addons that run ClickHouse clusters can let the operator reach them past their network policies.
	namespace: "clickhouse"
	chart: {
		source:     "clickhouse-operator-helm"
		repoURL:    "oci://ghcr.io/clickhouse"
		version:    parameter.version
		minVersion: "0.0.8"
	}
	values: {
		fullnameOverride: *"clickhouse-operator" | _
		// The webhook needs cert-manager; the operator validates what it reconciles without it.
		webhook: enabled: *false | _
		certManager: enabled: *false | _
		// The chart ships its CRDs in templates/, so an upgrade updates them.
		crd: enabled: *true | _
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			// 1.x applied the Altinity operator, its CRDs and a dashboard as these components, and Applications'
			// ClickHouseInstallations still run on it: leave what an upgrade finds running. Orphan, not strategy
			// never: a strategy is fixed when a resource is dispatched, and these were dispatched by 1.x.
			name: "keep-1x-operator"
			type: "garbage-collect"
			properties: rules: [{
				selector: componentNames: ["ck-operator", "ck-dashboard", "grafana-dashboard-clickhouse-operator"]
				propagation: "orphan"
			}]
		}]
	}
}
