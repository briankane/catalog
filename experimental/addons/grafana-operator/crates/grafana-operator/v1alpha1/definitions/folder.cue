folder: {
	type:        "component"
	alias:       "Grafana Folder"
	description: "A GrafanaFolder: a folder grafana-operator keeps in Grafana, for the app's dashboards to go in."
	attributes: {
		workload: {
			definition: {
				apiVersion: "grafana.integreatly.org/v1beta1"
				kind:       "GrafanaFolder"
			}
			type: "grafanafolders.grafana.integreatly.org"
		}
		status: {
			healthPolicy: #"""
				_c: *context.output.status.conditions | []
				_problems: [for c in _c if c.status == "True" if c.type == "NoMatchingInstance" || c.type == "NoMatchingFolder" || c.type == "FolderUIDMismatch" || c.type == "InvalidSpec" {c}]
				isHealth: len(_problems) == 0 && len([for c in _c if c.type == "FolderSynchronized" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				import "strings"

				_c: *context.output.status.conditions | []
				_labels: *context.output.spec.instanceSelector.matchLabels | {}
				_selector: strings.Join([for k, v in _labels {"\(k)=\(v)"}], ",")
				_none: [for c in _c if c.status == "True" if c.type == "NoMatchingInstance" {c}]
				_problems: [for c in _c if c.status == "True" if c.type == "NoMatchingFolder" || c.type == "FolderUIDMismatch" || c.type == "InvalidSpec" {"\(c.type): \(*c.message | c.reason)"}]
				_sync: [for c in _c if c.type == "FolderSynchronized" {*c.message | c.reason}]
				message: [
					if len(_none) > 0 {"No Grafana matches its instance selector \(_selector): is the grafana addon enabled with operator, or an instance labelled so?"},
					if len(_problems) > 0 {_problems[0]},
					if len(_sync) > 0 {_sync[0]},
					"Waiting for grafana-operator to apply it",
				][0]
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "GrafanaFolder"
		metadata: name: context.name
		spec: {
			instanceSelector: matchLabels: [if parameter.instanceSelector != _|_ {parameter.instanceSelector}, {"addons.oam.dev/grafana": "true"}][0]
			// The grafana addon's Grafana sits in its own namespace, never the app's.
			allowCrossNamespaceImport: true
			title: [if parameter.title != _|_ {parameter.title}, context.name][0]
			if parameter.parent != _|_ {parentFolderRef: parameter.parent}
			if parameter.uid != _|_ {uid: parameter.uid}
		}
	}

	parameter: {
		// +usage=The folder's title in Grafana. Default: the component's name
		// +ui:label=Title
		// +ui:placeholder=Shop
		title?: string & !=""
		// +usage=A folder component of this app to nest it in, by the component's name. Default: the top level
		// +ui:advanced
		// +ui:label=Parent Folder
		parent?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The folder's uid in Grafana, fixed once made. Default: one grafana-operator picks
		// +ui:advanced
		// +ui:label=UID
		uid?: =~"^[a-zA-Z0-9_-]{1,40}$"
		// +usage=Labels of the Grafana instances to put it in, fixed once made. Default: the grafana addon's own, addons.oam.dev/grafana=true
		// +ui:advanced
		// +ui:label=Instance Selector
		instanceSelector?: [string]: string
	}
}
