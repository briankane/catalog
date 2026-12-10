import "vela/test"

"installs ClickHouse's operator alone, without the webhook that needs cert-manager": test.#AddonRender & {
	addon: ".."
	expect: components: clickhouse: {
		type: "helmchart"
		properties: {
			chart: {source: "oci://ghcr.io/clickhouse/clickhouse-operator-helm", version: "0.0.8"}
			release: {name: "clickhouse", namespace: "clickhouse"}
			values: {
				fullnameOverride: "clickhouse-operator"
				webhook: enabled:     false
				certManager: enabled: false
				crd: enabled:         true
			}
		}
	}
}

"installs it as a HelmRelease from the OCI repository on Flux": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: clickhouse: properties: objects: [{
		kind: "HelmRepository"
		spec: {url: "oci://ghcr.io/clickhouse", type: "oci"}
	}, {
		kind: "HelmRelease"
		spec: {releaseName: "clickhouse", targetNamespace: "clickhouse", chart: spec: chart: "clickhouse-operator-helm"}
	}]
}

"an upgrade from 1.x leaves the Altinity operator and its CRDs running, and takes 1.x's parameters": test.#AddonRender & {
	addon: ".."
	parameter: {name: "addon-clickhouse", serviceType: "ClusterIP", grafanaDashbord: false}
	expect: application: spec: policies: [{
		name: "keep-1x-operator"
		type: "garbage-collect"
		properties: rules: [{
			selector: componentNames: ["ck-operator", "ck-dashboard", "grafana-dashboard-clickhouse-operator"]
			propagation: "orphan"
		}]
	}] @contains()
}

"chartInstall false installs the cluster component alone, for an operator already running, still releasing 1.x's": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: {"crate-clickhouse": _} @exact()
		application: spec: policies: [{name: "keep-1x-operator", type: "garbage-collect"}] @contains()
	}
}
