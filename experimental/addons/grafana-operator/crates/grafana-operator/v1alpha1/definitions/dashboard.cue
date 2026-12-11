import "encoding/json"

dashboard: {
	type:        "component"
	alias:       "Grafana Dashboard"
	description: "A GrafanaDashboard: a dashboard grafana-operator keeps in Grafana, from grafana.com, a URL, its JSON or a ConfigMap, in the folder you name."
	attributes: {
		workload: {
			definition: {
				apiVersion: "grafana.integreatly.org/v1beta1"
				kind:       "GrafanaDashboard"
			}
			type: "grafanadashboards.grafana.integreatly.org"
		}
		status: {
			healthPolicy: #"""
				_c: *context.output.status.conditions | []
				_problems: [for c in _c if c.status == "True" if c.type == "NoMatchingInstance" || c.type == "NoMatchingFolder" || c.type == "FolderUIDMismatch" || c.type == "InvalidSpec" {c}]
				isHealth: len(_problems) == 0 && len([for c in _c if c.type == "DashboardSynchronized" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				import "strings"

				_c: *context.output.status.conditions | []
				_labels: *context.output.spec.instanceSelector.matchLabels | {}
				_selector: strings.Join([for k, v in _labels {"\(k)=\(v)"}], ",")
				_none: [for c in _c if c.status == "True" if c.type == "NoMatchingInstance" {c}]
				_problems: [for c in _c if c.status == "True" if c.type == "NoMatchingFolder" || c.type == "FolderUIDMismatch" || c.type == "InvalidSpec" {"\(c.type): \(*c.message | c.reason)"}]
				_sync: [for c in _c if c.type == "DashboardSynchronized" {*c.message | c.reason}]
				message: [
					if len(_none) > 0 {"No Grafana matches its instance selector \(_selector): is the grafana addon enabled with operator, or an instance labelled so?"},
					if len(_problems) > 0 {_problems[0]},
					if len(_sync) > 0 {_sync[0]},
					"Waiting for grafana-operator to apply it",
				][0]
				"""#
			details: #"""
				uid: *context.output.status.uid | ""
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "GrafanaDashboard"
		metadata: name: context.name
		spec: {
			instanceSelector: matchLabels: [if parameter.instanceSelector != _|_ {parameter.instanceSelector}, {"addons.oam.dev/grafana": "true"}][0]
			// The grafana addon's Grafana sits in its own namespace, never the app's.
			allowCrossNamespaceImport: true
			if parameter.source.json != _|_ {json: parameter.source.json}
			if parameter.source.url != _|_ {url: parameter.source.url}
			if parameter.source.grafanaCom != _|_ {grafanaCom: parameter.source.grafanaCom}
			if parameter.source.configMap != _|_ {configMapRef: parameter.source.configMap}
			if parameter.folder != _|_ {folder: parameter.folder}
			if parameter.folderRef != _|_ {folderRef: parameter.folderRef}
			if parameter.datasources != _|_ {datasources: parameter.datasources}
			if parameter.uid != _|_ {uid: parameter.uid}
			if parameter.resyncPeriod != _|_ {resyncPeriod: parameter.resyncPeriod}
		}
	}

	errs: [
		if parameter.source.json != _|_ if !json.Valid(parameter.source.json) {"source.json is not valid JSON"},
		if parameter.folder != _|_ if parameter.folderRef != _|_ {"set folder or folderRef, not both"},
	]

	parameter: {
		// +usage=Where the dashboard comes from: grafana.com by id, a URL serving its JSON, the JSON itself, or a key of a ConfigMap in the app's namespace
		// +ui:label=Source
		// +ui:oneOf
		source: close({
			// +usage=A dashboard published on grafana.com
			// +ui:label=Grafana.com
			grafanaCom: {
				// +usage=Its id, the number in its grafana.com address, such as 1860 for Node Exporter Full
				// +ui:label=ID
				id: int & >0
				// +usage=Its revision. Default: the newest
				// +ui:label=Revision
				revision?: int & >0
			}
		}) | close({
			// +usage=A URL serving the dashboard's JSON, fetched by grafana-operator
			// +ui:label=URL
			// +ui:placeholder=https://example.com/dashboards/orders.json
			url: =~"^https?://"
		}) | close({
			// +usage=The dashboard's JSON model, as Grafana exports it
			// +ui:label=JSON
			// +ui:type=TextArea
			json: string
		}) | close({
			// +usage=A key of a ConfigMap in the app's namespace holding the dashboard's JSON
			// +ui:label=ConfigMap
			configMap: {
				// +usage=The ConfigMap's name
				// +ui:label=Name
				name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
				// +usage=The key holding the JSON
				// +ui:label=Key
				// +ui:placeholder=dashboard.json
				key: =~"^[-._a-zA-Z0-9]+$"
			}
		})
		// +usage=Title of the Grafana folder to put it in, made if missing. Default: General
		// +ui:label=Folder
		// +ui:placeholder=Shop
		folder?: string & !=""
		// +usage=A folder component of this app to put it in, by the component's name, in place of folder
		// +ui:advanced
		// +ui:label=Folder Component
		folderRef?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=Data sources for the dashboard's inputs: a dashboard exported for sharing asks for one per entry in its __inputs, such as DS_PROMETHEUS
		// +ui:advanced
		// +ui:label=Data Source Inputs
		// +ui:rowKey=inputName
		// +ui:itemLabel=inputName
		datasources?: [...{
			// +usage=The input's name, from the dashboard's __inputs
			// +ui:label=Input
			// +ui:placeholder=DS_PROMETHEUS
			inputName: string & !=""
			// +usage=The data source to use for it, by name, as Grafana lists it
			// +ui:label=Data Source
			// +ui:placeholder=Prometheus
			datasourceName: string & !=""
		}]
		// +usage=The dashboard's uid in Grafana, fixed once made. Default: the uid in its JSON, else the GrafanaDashboard's own
		// +ui:advanced
		// +ui:label=UID
		uid?: =~"^[a-zA-Z0-9_-]{1,40}$"
		// +usage=How often grafana-operator puts the dashboard back as written, undoing edits made in Grafana, as a duration such as 5m. Default: the operator's, 10m with the addon
		// +ui:advanced
		// +ui:label=Resync Period
		// +ui:type=Duration
		resyncPeriod?: =~"^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$"
		// +usage=Labels of the Grafana instances to put it in, fixed once made. Default: the grafana addon's own, addons.oam.dev/grafana=true
		// +ui:advanced
		// +ui:label=Instance Selector
		instanceSelector?: [string]: string
	}
}
