import (
	"list"
	"regexp"
	"strings"
)

"pod-monitor": {
	type:        "trait"
	alias:       "Prometheus PodMonitor"
	description: "Has Prometheus scrape the component's pods directly, with no Service: a PodMonitor selecting them by the label KubeVela puts on them, on a port given by name or number, and on more ports, each kept to some of the pods if need be, with credentials read from a Secret."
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
				import (
					"list"
					"strings"
				)

				_kinds: {prometheuses: "Prometheus", prometheusagents: "PrometheusAgent", alertmanagers: "Alertmanager", thanosrulers: "ThanosRuler"}
				_b: *context.outputs.monitor.status.bindings | []
				_by: [for b in _b for c in *b.conditions | [] if c.type == "Accepted" {
					who:      "\(*_kinds[b.resource] | b.resource) \(b.namespace)/\(b.name)"
					accepted: c.status == "True"
					why: [if c.message != _|_ {c.message}, if c.reason != _|_ {c.reason}, ""][0]
				}]
				_no: [for x in _by if !x.accepted {"\(x.who): \(x.why)"}]
				_yes: [for x in _by if x.accepted {x.who}]
				// The endpoints in the order they render, each additional one after the trait's own.
				_extra: *parameter.additionalEndpoints | []
				_eps: [for i, ep in *context.outputs.monitor.spec.podMetricsEndpoints | [] {
					port: [if ep.port != _|_ {ep.port}, if ep.portNumber != _|_ {"\(ep.portNumber)"}, ""][0]
					path: *ep.path | "/metrics"
					_pods: [if i > 0 {*_extra[i-1].pods | {}}, {}][0]
					pods: strings.Join([for k in list.SortStrings([for k, _ in _pods {k}]) {"\(k)=\(_pods[k])"}], ",")
				}]
				_onePath: len([for e in _eps if e.path != _eps[0].path {e}]) == 0
				_what: [for e in _eps {
					strings.Join([e.port, if !_onePath {"at \(e.path)"}, if e.pods != "" {"(\(e.pods) only)"}], " ")
				}]
				_n: len(_what)
				_list: [
					if _n > 1 {"\(strings.Join(list.Slice(_what, 0, _n-1), ", ")) and \(_what[_n-1])"},
					if _n == 1 {_what[0]},
					"",
				][0]
				_scraped: "Scraped on port\([if _n > 1 {"s"}, ""][0]) \(_list)\([if _onePath && _n > 0 {" at \(_eps[0].path)"}, ""][0])"
				message: [
					if len(_no) > 0 {"Rejected by \(strings.Join(_no, "; "))"},
					if len(_yes) > 0 {"\(_scraped) by \(strings.Join(_yes, ", "))"},
					"No Prometheus reports selecting it: check its labels against the addon's monitorLabels, or that the operator runs with StatusForConfigurationResources",
				][0]
				"""#
			details: #"""
				import "strings"

				$b: *context.outputs.monitor.status.bindings | []
				$eps: *context.outputs.monitor.spec.podMetricsEndpoints | []
				$ports: [for ep in $eps {[if ep.port != _|_ {ep.port}, if ep.portNumber != _|_ {"\(ep.portNumber)"}, ""][0]}]
				port: *$ports[0] | ""
				path: *$eps[0].path | "/metrics"
				ports: strings.Join($ports, ",")
				scrapedBy: strings.Join([for b in $b for c in *b.conditions | [] if c.type == "Accepted" && c.status == "True" {"\(b.namespace)/\(b.name)"}], ",")
				"""#
		}
	}
}

template: {
	// The trait's own endpoint, then each additional one, with what it leaves out taken from the trait's.
	let _endpoints = [{
		port:               parameter.port
		path:               parameter.path
		scheme:             parameter.scheme
		insecureSkipVerify: parameter.insecureSkipVerify
		if parameter.interval != _|_ {interval: parameter.interval}
		if parameter.timeout != _|_ {timeout: parameter.timeout}
		if parameter.basicAuth != _|_ {basicAuth: parameter.basicAuth}
		if parameter.bearerToken != _|_ {bearerToken: parameter.bearerToken}
	}, if parameter.additionalEndpoints != _|_ for e in parameter.additionalEndpoints {
		port: e.port
		path: [if e.path != _|_ {e.path}, parameter.path][0]
		scheme: [if e.scheme != _|_ {e.scheme}, parameter.scheme][0]
		insecureSkipVerify: [if e.insecureSkipVerify != _|_ {e.insecureSkipVerify}, parameter.insecureSkipVerify][0]
		if e.interval != _|_ {interval: e.interval}
		if e.interval == _|_ if parameter.interval != _|_ {interval: parameter.interval}
		if e.timeout != _|_ {timeout: e.timeout}
		if e.timeout == _|_ if parameter.timeout != _|_ {timeout: parameter.timeout}

		// An endpoint naming either credential uses its own, and none of the trait's.
		if e.basicAuth != _|_ {basicAuth: e.basicAuth}
		if e.bearerToken != _|_ {bearerToken: e.bearerToken}
		if e.basicAuth == _|_ if e.bearerToken == _|_ {
			if parameter.basicAuth != _|_ {basicAuth: parameter.basicAuth}
			if parameter.bearerToken != _|_ {bearerToken: parameter.bearerToken}
		}
		if e.podTargetLabels != _|_ {podTargetLabels: e.podTargetLabels}
		if e.pods != _|_ {pods: e.pods}
	}]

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
			podMetricsEndpoints: [for ep in _endpoints {
				if (ep.port & string) != _|_ {port: ep.port}
				if (ep.port & int) != _|_ {portNumber: ep.port}
				path:   ep.path
				scheme: ep.scheme
				if ep.interval != _|_ {interval: ep.interval}
				if ep.timeout != _|_ {scrapeTimeout: ep.timeout}
				if ep.basicAuth != _|_ {
					basicAuth: {
						username: {name: ep.basicAuth.secret, key: ep.basicAuth.usernameKey}
						password: {name: ep.basicAuth.secret, key: ep.basicAuth.passwordKey}
					}
				}
				if ep.bearerToken != _|_ {
					authorization: {
						type: "Bearer"
						credentials: {name: ep.bearerToken.secret, key: ep.bearerToken.key}
					}
				}
				if ep.scheme == "https" if ep.insecureSkipVerify {tlsConfig: insecureSkipVerify: true}

				// The pods an endpoint is kept to are matched as the operator matches a selector: the label present,
				// with exactly that value. Its own podTargetLabels are copied the way spec.podTargetLabels are.
				let _keep = [if ep.pods != _|_ for k in list.SortStrings([for k, _ in ep.pods {k}]) {
					let _l = regexp.ReplaceAll("[^a-zA-Z0-9_]", k, "_")
					action: "keep"
					sourceLabels: ["__meta_kubernetes_pod_label_\(_l)", "__meta_kubernetes_pod_labelpresent_\(_l)"]
					regex: "(\(strings.Replace(ep.pods[k], ".", "\\.", -1)));true"
				}]
				let _copy = [if ep.podTargetLabels != _|_ for k in ep.podTargetLabels {
					let _l = regexp.ReplaceAll("[^a-zA-Z0-9_]", k, "_")
					sourceLabels: ["__meta_kubernetes_pod_label_\(_l)"]
					targetLabel: _l
				}]
				if len(_keep)+len(_copy) > 0 {relabelings: list.Concat([_keep, _copy])}
			}]
		}
	}

	let _labelName = "^([a-z0-9]([-a-z0-9.]*[a-z0-9])?/)?[A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?$"
	let _keys = [for ep in _endpoints {"\(ep.port) at \(ep.path)"}]
	errs: [
		if parameter.basicAuth != _|_ if parameter.bearerToken != _|_ {"give basicAuth or bearerToken, not both: an endpoint takes one"},
		if parameter.additionalEndpoints != _|_ for e in parameter.additionalEndpoints if e.basicAuth != _|_ if e.bearerToken != _|_ {
			"additionalEndpoints: \(e.port): give basicAuth or bearerToken, not both: an endpoint takes one"
		},
		if parameter.additionalEndpoints != _|_ for e in parameter.additionalEndpoints if e.pods != _|_ for k, _ in e.pods if !(k =~ _labelName) {
			"additionalEndpoints: \(e.port): pods: \(k) isn't a label name"
		},
		for i, k in _keys if list.Contains(list.Slice(_keys, 0, i), k) {
			"additionalEndpoints: \(k) is scraped twice: give each endpoint its own port or path"
		},
	]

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
		// +usage=More ports to scrape on the same pods, such as the ones only a Ray head serves. Each takes the trait's path, interval, timeout, scheme and credentials unless it sets its own
		// +ui:advanced
		// +ui:label=Additional Endpoints
		// +ui:rowKey=port
		// +ui:itemLabel=port
		additionalEndpoints?: [...{
			// +usage=The container port to scrape, by its name or its number
			// +ui:label=Port
			// +ui:placeholder=as-metrics or 9100
			port: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" | int & >=1 & <=65535
			// +usage=Scrape only the pods that also carry these labels, such as ray.io/node-type: head for the ports only a Ray head serves. Default: every pod the trait scrapes
			// +ui:label=Only Pods Labelled
			pods?: [string]: =~"^(([A-Za-z0-9][-A-Za-z0-9_.]*)?[A-Za-z0-9])?$"
			// +usage=Path the metrics are served on. Default: the trait's
			// +ui:label=Path
			// +ui:placeholder=/metrics
			path?: =~"^/"
			// +usage=How often to scrape, such as 30s or 1m. Default: the trait's
			// +ui:advanced
			// +ui:label=Interval
			// +ui:placeholder=30s
			interval?: =~"^[0-9]+(ms|s|m|h)$"
			// +usage=How long a scrape may take before it counts as failed. Default: the trait's
			// +ui:advanced
			// +ui:label=Timeout
			// +ui:placeholder=10s
			timeout?: =~"^[0-9]+(ms|s|m|h)$"
			// +usage=http, or https for an endpoint serving TLS. Default: the trait's
			// +ui:advanced
			// +ui:label=Scheme
			// +ui:optionLabel=http:HTTP
			// +ui:optionLabel=https:HTTPS
			scheme?: "http" | "https"
			// +usage=With https, accept the endpoint's certificate without checking it. Default: the trait's
			// +ui:advanced
			// +ui:label=Skip TLS Verify
			// +ui:showWhen=scheme == "https"
			insecureSkipVerify?: bool
			// +usage=More pod labels copied onto this endpoint's series only, beside the trait's own Pod Target Labels
			// +ui:advanced
			// +ui:label=Pod Target Labels
			// +ui:placeholder=app.kubernetes.io/version
			podTargetLabels?: [...=~"^([a-z0-9]([-a-z0-9.]*[a-z0-9])?/)?[A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?$"]
			// +usage=Sign in with a username and password from a Secret in this namespace instead of the trait's credentials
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
			// +usage=Send a bearer token from a Secret in this namespace instead of the trait's credentials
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
		}]
	}
}
