"scrape-config": {
	type:        "component"
	alias:       "Prometheus Scrape Config"
	description: "A ScrapeConfig: has Prometheus scrape targets outside the cluster by address, such as a database host or an appliance's exporter, with credentials read from a Secret."
	attributes: {
		workload: {
			definition: {
				apiVersion: "monitoring.coreos.com/v1alpha1"
				kind:       "ScrapeConfig"
			}
			type: "scrapeconfigs.monitoring.coreos.com"
		}
		status: {
			// With the operator's StatusForConfigurationResources gate, each Prometheus selecting the ScrapeConfig
			// reports whether it took it.
			healthPolicy: #"""
				isHealth: len([for b in *context.output.status.bindings | [] for c in *b.conditions | [] if c.type == "Accepted" && c.status == "False" {c}]) == 0
				"""#
			customStatus: #"""
				import "strings"

				_kinds: {prometheuses: "Prometheus", prometheusagents: "PrometheusAgent", alertmanagers: "Alertmanager", thanosrulers: "ThanosRuler"}
				_b: *context.output.status.bindings | []
				_by: [for b in _b for c in *b.conditions | [] if c.type == "Accepted" {
					who:      "\(*_kinds[b.resource] | b.resource) \(b.namespace)/\(b.name)"
					accepted: c.status == "True"
					why: [if c.message != _|_ {c.message}, if c.reason != _|_ {c.reason}, ""][0]
				}]
				_no: [for x in _by if !x.accepted {"\(x.who): \(x.why)"}]
				_yes: [for x in _by if x.accepted {x.who}]
				_targets: len([for s in *context.output.spec.staticConfigs | [] for t in *s.targets | [] {t}])
				message: [
					if len(_no) > 0 {"Rejected by \(strings.Join(_no, "; "))"},
					if len(_yes) > 0 {"\(_targets) targets, scraped by \(strings.Join(_yes, ", "))"},
					"\(_targets) targets. No Prometheus reports selecting it: check its labels against the addon's monitorLabels, or that the operator runs with StatusForConfigurationResources",
				][0]
				"""#
			details: #"""
				import "strings"

				targets: strings.Join([for s in *context.output.spec.staticConfigs | [] for t in *s.targets | [] {t}], ",")
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "monitoring.coreos.com/v1alpha1"
		kind:       "ScrapeConfig"
		metadata: {
			name: context.name
			if parameter.monitorLabels != _|_ {labels: parameter.monitorLabels}
		}
		spec: {
			staticConfigs: [{
				targets: parameter.targets
				if parameter.targetLabels != _|_ {labels: parameter.targetLabels}
			}]
			metricsPath: parameter.path
			scheme:      parameter.scheme
			if parameter.interval != _|_ {scrapeInterval: parameter.interval}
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
		}
	}

	errs: [if parameter.basicAuth != _|_ if parameter.bearerToken != _|_ {"give basicAuth or bearerToken, not both: a target takes one"}]

	parameter: {
		// +usage=The targets to scrape, each a host and port, such as db-1.example.com:9187
		// +ui:label=Targets
		// +ui:placeholder=db-1.example.com:9187
		targets: [=~"^[^\\s/]+:[0-9]+$", ...=~"^[^\\s/]+:[0-9]+$"]
		// +usage=Labels added to every series scraped from these targets, such as env: prod
		// +ui:label=Target Labels
		targetLabels?: [string]: string
		// +usage=Path the metrics are served on. Default: /metrics
		// +ui:label=Path
		// +ui:placeholder=/metrics
		path: *"/metrics" | =~"^/"
		// +usage=http, or https for targets serving TLS
		// +ui:label=Scheme
		// +ui:optionLabel=http:HTTP
		// +ui:optionLabel=https:HTTPS
		scheme: *"http" | "https"
		// +usage=With https, accept the targets' certificates without checking them, such as self-signed ones
		// +ui:advanced
		// +ui:label=Skip TLS Verify
		// +ui:showWhen=scheme == "https"
		insecureSkipVerify: *false | bool
		// +usage=How often to scrape, such as 30s or 1m. Default: the Prometheus's own, 30s with the addon
		// +ui:label=Interval
		// +ui:placeholder=30s
		interval?: =~"^[0-9]+(ms|s|m|h)$"
		// +usage=How long a scrape may take before it counts as failed, no longer than the interval. Default: the Prometheus's own
		// +ui:advanced
		// +ui:label=Timeout
		// +ui:placeholder=10s
		timeout?: =~"^[0-9]+(ms|s|m|h)$"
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
		// +usage=Send a bearer token from a Secret in this namespace, never written here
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
		// +usage=Labels on the ScrapeConfig, for a Prometheus that picks up only configs carrying them: the prometheus addon's monitorLabels
		// +ui:advanced
		// +ui:label=Monitor Labels
		monitorLabels?: [string]: string
	}
}
