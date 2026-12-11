import "vela/test"

_dashboard: {
	definition: "../crates/grafana-operator/v1alpha1/definitions/dashboard"
	context: {name: "orders", namespace: "shop"}
}

// What every dashboard carries: the grafana addon's Grafana by its label, from any namespace.
_selected: {
	instanceSelector: {matchLabels: {"addons.oam.dev/grafana": "true"} @exact()} @exact()
	allowCrossNamespaceImport: true
}

_synced: {type: "DashboardSynchronized", status: "True", reason: "ApplySuccessful", message: "Dashboard was successfully applied to 1 instances", lastTransitionTime: "2026-12-11T10:00:00Z"}

"a dashboard from grafana.com, by id and revision": test.#ComponentRender & _dashboard & {
	parameter: source: grafanaCom: {id: 1860, revision: 37}
	expect: output: {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "GrafanaDashboard"
		metadata: name: "orders"
		spec: _selected & {grafanaCom: {id: 1860, revision: 37} @exact()} @exact()
	}
}

"a dashboard from its JSON, in a folder, with its data source inputs mapped": test.#ComponentRender & _dashboard & {
	parameter: {
		source: json: #"{"title": "Orders", "panels": []}"#
		folder: "Shop"
		datasources: [{inputName: "DS_PROMETHEUS", datasourceName: "Prometheus"}]
		uid:          "orders"
		resyncPeriod: "5m"
	}
	expect: output: spec: _selected & {
		json:   #"{"title": "Orders", "panels": []}"#
		folder: "Shop"
		datasources: [{inputName: "DS_PROMETHEUS", datasourceName: "Prometheus"}] @exact()
		uid:          "orders"
		resyncPeriod: "5m"
	} @exact()
}

"a dashboard from a URL, in a folder component of the same app": test.#ComponentRender & _dashboard & {
	parameter: {source: url: "https://example.com/orders.json", folderRef: "shop-folder"}
	expect: output: spec: _selected & {url: "https://example.com/orders.json", folderRef: "shop-folder"} @exact()
}

"a dashboard from a ConfigMap key": test.#ComponentRender & _dashboard & {
	parameter: source: configMap: {name: "orders-dashboards", key: "orders.json"}
	expect: output: spec: _selected & {configMapRef: {name: "orders-dashboards", key: "orders.json"} @exact()} @exact()
}

"instanceSelector picks another Grafana": test.#ComponentRender & _dashboard & {
	parameter: {source: grafanaCom: id: 1860, instanceSelector: team: "shop"}
	expect: output: spec: instanceSelector: {matchLabels: {team: "shop"} @exact()} @exact()
}

"refuses JSON that doesn't parse": test.#ComponentRender & _dashboard & {
	parameter: source: json: #"{"title": "Orders""#
	expect: error: =~"source.json is not valid JSON"
}

"refuses a folder and a folderRef together": test.#ComponentRender & _dashboard & {
	parameter: {source: grafanaCom: id: 1860, folder: "Shop", folderRef: "shop-folder"}
	expect: error: =~"set folder or folderRef, not both"
}

"refuses two sources at once": test.#ComponentRender & _dashboard & {
	parameter: source: {grafanaCom: id: 1860, url: "https://example.com/orders.json"}
	expect: error: =~"source"
}

"refuses a URL that isn't http": test.#ComponentRender & _dashboard & {
	parameter: source: url: "ftp://example.com/orders.json"
	expect: error: =~"ftp://example.com/orders.json"
}

"refuses a resyncPeriod the operator can't read": test.#ComponentRender & _dashboard & {
	parameter: {source: grafanaCom: id: 1860, resyncPeriod: "5 minutes"}
	expect: error: =~"5 minutes"
}

"healthy once synchronized, with the operator's word for it": test.#ComponentStatus & _dashboard & {
	parameter: source: grafanaCom: id: 1860
	observed: output: status: {uid: "rYdddlPWk", conditions: [_synced]}
	expect: {
		healthy: true
		message: "Dashboard was successfully applied to 1 instances"
		details: uid: "rYdddlPWk"
	}
}

"unhealthy when no Grafana matches": test.#ComponentStatus & _dashboard & {
	parameter: source: grafanaCom: id: 1860
	observed: output: status: conditions: [{type: "NoMatchingInstance", status: "True", reason: "EmptyAPIReply", message: "None of the available Grafana instances matched the selector, skipping reconciliation", lastTransitionTime: "2026-12-11T10:00:00Z"}]
	expect: {
		healthy: false
		message: "No Grafana matches its instance selector addons.oam.dev/grafana=true: is the grafana addon enabled with operator, or an instance labelled so?"
	}
}

"unhealthy when Grafana refuses it, with the reason": test.#ComponentStatus & _dashboard & {
	parameter: source: grafanaCom: id: 1860
	observed: output: status: conditions: [{type: "DashboardSynchronized", status: "False", reason: "ApplyFailed", message: "Dashboard failed to be applied for 1 out of 1 instances. Errors:\n- grafana/grafana: 412 Precondition Failed", lastTransitionTime: "2026-12-11T10:00:00Z"}]
	expect: {
		healthy: false
		message: =~"^Dashboard failed to be applied for 1 out of 1 instances"
	}
}

"unhealthy when its folder doesn't exist": test.#ComponentStatus & _dashboard & {
	parameter: {source: grafanaCom: id: 1860, folderRef: "missing"}
	observed: output: status: conditions: [_synced, {type: "NoMatchingFolder", status: "True", reason: "NotFound", message: "folder missing not found", lastTransitionTime: "2026-12-11T10:00:00Z"}]
	expect: {
		healthy: false
		message: "NoMatchingFolder: folder missing not found"
	}
}

"waiting before the operator has seen it": test.#ComponentStatus & _dashboard & {
	parameter: source: grafanaCom: id: 1860
	observed: output: status: {}
	expect: {
		healthy: false
		message: "Waiting for grafana-operator to apply it"
	}
}
