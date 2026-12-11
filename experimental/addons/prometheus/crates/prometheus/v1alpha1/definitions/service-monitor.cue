"service-monitor": {
	type:        "trait"
	alias:       "Prometheus ServiceMonitor"
	description: "Has Prometheus scrape the component's Service: a ServiceMonitor selecting it by the labels KubeVela puts on it, on a named port and path."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps"]
		podDisruptive: false
		status: {
			// With the operator's StatusForConfigurationResources gate, each Prometheus selecting the ServiceMonitor
			// reports whether it took it.
			healthPolicy: #"""
				isHealth: len([for b in *context.outputs.monitor.status.bindings | [] for c in *b.conditions | [] if c.type == "Accepted" && c.status == "False" {c}]) == 0
				"""#
			customStatus: #"""
				import "strings"

				_kinds: {prometheuses: "Prometheus", prometheusagents: "PrometheusAgent", alertmanagers: "Alertmanager", thanosrulers: "ThanosRuler"}
				_b: *context.outputs.monitor.status.bindings | []
				_by: [for b in _b for c in *b.conditions | [] if c.type == "Accepted" {
					who:      "\(*_kinds[b.resource] | b.resource) \(b.namespace)/\(b.name)"
					accepted: c.status == "True"
					why: [if c.message != _|_ {c.message}, if c.reason != _|_ {c.reason}, ""][0]
				}]
				_no: [for x in _by if !x.accepted {"\(x.who): \(x.why)"}]
				_yes: [for x in _by if x.accepted {x.who}]
				_ep: *context.outputs.monitor.spec.endpoints[0] | {}
				message: [
					if len(_no) > 0 {"Rejected by \(strings.Join(_no, "; "))"},
					if len(_yes) > 0 {"Scraped on port \(*_ep.port | "") at \(*_ep.path | "/metrics") by \(strings.Join(_yes, ", "))"},
					"No Prometheus reports selecting it: check its labels against the addon's monitorLabels, or that the operator runs with StatusForConfigurationResources",
				][0]
				"""#
			details: #"""
				import "strings"

				$b: *context.outputs.monitor.status.bindings | []
				$ep: *context.outputs.monitor.spec.endpoints[0] | {}
				port: *$ep.port | ""
				path: *$ep.path | "/metrics"
				scrapedBy: strings.Join([for b in $b for c in *b.conditions | [] if c.type == "Accepted" && c.status == "True" {"\(b.namespace)/\(b.name)"}], ",")
				"""#
		}
	}
}

template: {
	outputs: monitor: {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "ServiceMonitor"
		metadata: {
			name: context.name
			if parameter.monitorLabels != _|_ {labels: parameter.monitorLabels}
		}
		spec: {
			selector: matchLabels: [if parameter.selector != _|_ {parameter.selector}, {
				"app.oam.dev/name":      context.appName
				"app.oam.dev/component": context.name
			}][0]
			endpoints: [{
				port:   parameter.port
				path:   parameter.path
				scheme: parameter.scheme
				if parameter.interval != _|_ {interval: parameter.interval}
				if parameter.timeout != _|_ {scrapeTimeout: parameter.timeout}
				if parameter.scheme == "https" if parameter.insecureSkipVerify {tlsConfig: insecureSkipVerify: true}
			}]
		}
	}

	parameter: {
		// +usage=Name of the Service port to scrape. A webservice names each port port- and its number unless the port sets its own name, so port 8080 is port-8080
		// +ui:label=Port Name
		// +ui:placeholder=port-8080
		port: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Path the metrics are served on. Default: /metrics
		// +ui:label=Path
		// +ui:placeholder=/metrics
		path: *"/metrics" | =~"^/"
		// +usage=How often to scrape, such as 30s or 1m. Default: the Prometheus's own, 30s with the addon
		// +ui:label=Interval
		// +ui:placeholder=30s
		interval?: =~"^[0-9]+(ms|s|m|h)$"
		// +usage=How long a scrape may take before it counts as failed, no longer than the interval. Default: the Prometheus's own
		// +ui:advanced
		// +ui:label=Timeout
		// +ui:placeholder=10s
		timeout?: =~"^[0-9]+(ms|s|m|h)$"
		// +usage=http, or https for an endpoint serving TLS
		// +ui:advanced
		// +ui:label=Scheme
		// +ui:optionLabel=http:HTTP
		// +ui:optionLabel=https:HTTPS
		scheme: *"http" | "https"
		// +usage=With https, accept the endpoint's certificate without checking it, such as a self-signed one
		// +ui:advanced
		// +ui:label=Skip TLS Verify
		// +ui:showWhen=scheme == "https"
		insecureSkipVerify: *false | bool
		// +usage=Labels on the ServiceMonitor, for a Prometheus that picks up only monitors carrying them: the prometheus addon's monitorLabels
		// +ui:advanced
		// +ui:label=Monitor Labels
		monitorLabels?: [string]: string
		// +usage=Labels of the Service to scrape, in place of the component's: KubeVela labels what it renders with app.oam.dev/name and app.oam.dev/component. Set it for a Service the component didn't render
		// +ui:advanced
		// +ui:label=Service Selector
		selector?: [string]: string
	}
}
