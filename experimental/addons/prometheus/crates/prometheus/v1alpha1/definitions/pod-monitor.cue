"pod-monitor": {
	type:        "trait"
	alias:       "Prometheus PodMonitor"
	description: "Has Prometheus scrape the component's pods directly, with no Service: a PodMonitor selecting them by the label KubeVela puts on them, on a port given by name or number, with credentials read from a Secret."
	attributes: {
		// Any workload whose pods carry the component's label (or the selector's) fits, operators' own kinds such as
		// RayCluster included.
		appliesToWorkloads: ["*"]
		podDisruptive: false
		status: {
			// With the operator's StatusForConfigurationResources gate, each Prometheus selecting the PodMonitor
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
				_ep: *context.outputs.monitor.spec.podMetricsEndpoints[0] | {}
				_port: [if _ep.port != _|_ {_ep.port}, if _ep.portNumber != _|_ {"\(_ep.portNumber)"}, ""][0]
				message: [
					if len(_no) > 0 {"Rejected by \(strings.Join(_no, "; "))"},
					if len(_yes) > 0 {"Scraped on port \(_port) at \(*_ep.path | "/metrics") by \(strings.Join(_yes, ", "))"},
					"No Prometheus reports selecting it: check its labels against the addon's monitorLabels, or that the operator runs with StatusForConfigurationResources",
				][0]
				"""#
			details: #"""
				import "strings"

				$b: *context.outputs.monitor.status.bindings | []
				$ep: *context.outputs.monitor.spec.podMetricsEndpoints[0] | {}
				port: [if $ep.port != _|_ {$ep.port}, if $ep.portNumber != _|_ {"\($ep.portNumber)"}, ""][0]
				path: *$ep.path | "/metrics"
				scrapedBy: strings.Join([for b in $b for c in *b.conditions | [] if c.type == "Accepted" && c.status == "True" {"\(b.namespace)/\(b.name)"}], ",")
				"""#
		}
	}
}

template: {
	outputs: monitor: {
		apiVersion: "monitoring.coreos.com/v1"
		kind:       "PodMonitor"
		metadata: {
			name: context.name
			if parameter.monitorLabels != _|_ {labels: parameter.monitorLabels}
		}
		spec: {
			selector: matchLabels: [if parameter.selector != _|_ {parameter.selector}, {"app.oam.dev/component": context.name}][0]
			if parameter.podTargetLabels != _|_ {podTargetLabels: parameter.podTargetLabels}
			podMetricsEndpoints: [{
				if (parameter.port & string) != _|_ {port: parameter.port}
				if (parameter.port & int) != _|_ {portNumber: parameter.port}
				path:   parameter.path
				scheme: parameter.scheme
				if parameter.interval != _|_ {interval: parameter.interval}
				if parameter.timeout != _|_ {scrapeTimeout: parameter.timeout}
				if parameter.basicAuth != _|_ {
					basicAuth: {
						username: {name: parameter.basicAuth.secret, key: parameter.basicAuth.usernameKey}
						password: {name: parameter.basicAuth.secret, key: parameter.basicAuth.passwordKey}
					}
				}
				if parameter.bearerToken != _|_ {
					authorization: {
						type: "Bearer"
						credentials: {name: parameter.bearerToken.secret, key: parameter.bearerToken.key}
					}
				}
				if parameter.scheme == "https" if parameter.insecureSkipVerify {tlsConfig: insecureSkipVerify: true}
			}]
		}
	}

	errs: [if parameter.basicAuth != _|_ if parameter.bearerToken != _|_ {"give basicAuth or bearerToken, not both: an endpoint takes one"}]

	parameter: {
		// +usage=The container port to scrape, by its name or its number. The container must declare it, as a webservice's ports do: a worker declares none, so isn't scraped
		// +ui:label=Port
		// +ui:placeholder=metrics or 9090
		port: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" | int & >=1 & <=65535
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
		// +usage=Pod labels copied onto every series scraped, named with _ for each . and /: ray.io/cluster becomes ray_io_cluster, which KubeRay's dashboards filter on
		// +ui:advanced
		// +ui:label=Pod Target Labels
		// +ui:placeholder=ray.io/cluster
		podTargetLabels?: [...=~"^([a-z0-9]([-a-z0-9.]*[a-z0-9])?/)?[A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?$"]
		// +usage=Sign in with a username and password from a Secret in this namespace, never written here
		// +ui:advanced
		// +ui:label=Basic Auth
		basicAuth?: {
			// +usage=The Secret holding them
			// +ui:label=Secret
			// +ui:optionsFrom=secrets
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Its key holding the username. Default: username
			// +ui:label=Username Key
			usernameKey: *"username" | string
			// +usage=Its key holding the password. Default: password
			// +ui:label=Password Key
			passwordKey: *"password" | string
		}
		// +usage=Send a bearer token from a Secret in this namespace, never written here, such as the one a RayCluster's token auth reads
		// +ui:advanced
		// +ui:label=Bearer Token
		bearerToken?: {
			// +usage=The Secret holding it
			// +ui:label=Secret
			// +ui:optionsFrom=secrets
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Its key holding the token. Default: token
			// +ui:label=Key
			key: *"token" | string
		}
		// +usage=Labels on the PodMonitor, for a Prometheus that picks up only monitors carrying them: the prometheus addon's monitorLabels
		// +ui:advanced
		// +ui:label=Monitor Labels
		monitorLabels?: [string]: string
		// +usage=Labels of the pods to scrape, in place of the component's: KubeVela's workloads label their pods app.oam.dev/component. Set it for pods made some other way
		// +ui:advanced
		// +ui:label=Pod Selector
		selector?: [string]: string
	}
}
