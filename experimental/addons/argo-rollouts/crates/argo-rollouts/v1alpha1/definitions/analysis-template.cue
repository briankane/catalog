"analysis-template": {
	type:        "component"
	alias:       "Analysis Template"
	description: "An Argo Rollouts AnalysisTemplate: metrics from Prometheus, Datadog or a web endpoint, each with the condition it must meet, for a Rollout's steps or the analysis step to check."
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		status: {
			// A template is only read when a run starts, so it has nothing to report beyond being there.
			healthPolicy: "isHealth: true"
			customStatus: #"""
				import "strings"

				_m: [for m in *context.output.spec.metrics | [] {m.name}]
				message: "\(len(_m)) metrics: \(strings.Join(_m, ", "))"
				"""#
			details: #"""
				import "strings"

				kind: context.output.kind
				metrics: strings.Join([for m in *context.output.spec.metrics | [] {m.name}], ", ")
				"""#
		}
	}
}

template: {
	_names: [for m in parameter.metrics {m.name}]
	_dups: [for i, n in _names if len([for j, o in _names if j < i && o == n {o}]) > 0 {n}]

	errs: [
		for m in parameter.metrics if m.successCondition == _|_ && m.failureCondition == _|_ {
			"metric \(m.name) needs a successCondition or a failureCondition: with neither it always passes"
		},
		for a in *parameter.args | [] if a.value != _|_ && a.secret != _|_ {"args \(a.name): give a value or a secret, not both"},
		if len(_dups) > 0 {"metric names must be unique: \(_dups[0])"},
	]

	output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind: [if parameter.clusterScoped {"ClusterAnalysisTemplate"}, "AnalysisTemplate"][0]
		metadata: name: context.name
		spec: {
			if parameter.args != _|_ {args: [for a in parameter.args {
				name: a.name
				if a.value != _|_ {value: a.value}
				if a.secret != _|_ {valueFrom: secretKeyRef: a.secret}
			}]}
			metrics: [for m in parameter.metrics {
				name: m.name
				for k in ["interval", "count", "initialDelay", "successCondition", "failureCondition", "failureLimit", "inconclusiveLimit", "consecutiveErrorLimit"] if m[k] != _|_ {
					(k): m[k]
				}
				provider: {
					if m.provider.prometheus != _|_ {prometheus: {
						address: *m.provider.prometheus.address | "http://prometheus-prometheus.monitoring.svc:9090"
						query:   m.provider.prometheus.query
						if m.provider.prometheus.timeout != _|_ {timeout: m.provider.prometheus.timeout}
					}}
					if m.provider.datadog != _|_ {datadog: {
						apiVersion: "v2"
						query:      m.provider.datadog.query
						// Datadog's own window for the query; the metric's interval when it has one.
						if m.interval != _|_ {interval: m.interval}
						if m.provider.datadog.aggregator != _|_ {aggregator: m.provider.datadog.aggregator}
						if m.provider.datadog.secret != _|_ {secretRef: {name: m.provider.datadog.secret, namespaced: true}}
					}}
					if m.provider.web != _|_ {web: {
						url:    m.provider.web.url
						method: *m.provider.web.method | "GET"
						for k in ["jsonPath", "headers", "body", "timeoutSeconds", "insecure"] if m.provider.web[k] != _|_ {
							(k): m.provider.web[k]
						}
					}}
				}
			}]
		}
	}

	parameter: {
		// +usage=A ClusterAnalysisTemplate, which Rollouts in every namespace can use, rather than one in the Application's namespace
		// +ui:label=Cluster Scoped
		clusterScoped: *false | bool
		// +usage=Arguments the metrics read by name, as {{args.service}} for one named service: each with a default value, one from a Secret, or none so every run must give it
		// +ui:label=Arguments
		// +ui:rowKey=name
		args?: [...{
			// +ui:label=Name
			// +ui:placeholder=service
			name: =~"^[A-Za-z0-9_-]+$"
			// +usage=Its default value
			// +ui:label=Value
			value?: string
			// +usage=Its value from a key of a Secret in the namespace, for a token
			// +ui:label=From Secret
			secret?: {
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				name: string & !=""
				// +ui:label=Key
				key: string & !=""
			}
		}]
		// +usage=What to measure, and when it passes
		// +ui:label=Metrics
		// +ui:rowKey=name
		metrics: [...{
			// +ui:label=Name
			// +ui:placeholder=success-rate
			name: =~"^[A-Za-z0-9_.-]+$"
			// +usage=How often to measure, such as 1m. Default: once
			// +ui:label=Interval
			// +ui:type=Duration
			interval?: =~"^([0-9]+(ms|s|m|h))+$"
			// +usage=How many times to measure. Default: once, or forever with an interval in background analysis
			// +ui:label=Count
			count?: int & >0
			// +usage=How long to wait before the first measurement, such as 5m
			// +ui:advanced
			// +ui:label=Initial Delay
			// +ui:type=Duration
			initialDelay?: =~"^([0-9]+(ms|s|m|h))+$"
			// +usage=An expression on result a measurement must meet to count as successful, such as result[0] >= 0.95
			// +ui:label=Success Condition
			// +ui:placeholder=result[0] >= 0.95
			successCondition?: string & !=""
			// +usage=An expression on result that marks a measurement failed, such as result[0] < 0.9
			// +ui:label=Failure Condition
			failureCondition?: string & !=""
			// +usage=Failed measurements allowed before the analysis fails. Default: 0
			// +ui:label=Failure Limit
			failureLimit?: int & >=0
			// +usage=Inconclusive measurements allowed before the analysis is inconclusive. Default: 0
			// +ui:advanced
			// +ui:label=Inconclusive Limit
			inconclusiveLimit?: int & >=0
			// +usage=Errors in a row, such as an unreachable Prometheus, before the analysis errors. Default: 4
			// +ui:advanced
			// +ui:label=Consecutive Error Limit
			consecutiveErrorLimit?: int & >=0
			// +usage=Where the measurement comes from
			// +ui:label=Provider
			// +ui:oneOf
			provider: close({
				// +ui:label=Prometheus
				prometheus: {
					// +usage=Prometheus's URL. Default: the prometheus addon's, http://prometheus-prometheus.monitoring.svc:9090
					// +ui:label=Address
					// +ui:placeholder=http://prometheus-prometheus.monitoring.svc:9090
					address?: =~"^https?://"
					// +usage=PromQL, reading arguments as {{args.service}}
					// +ui:label=Query
					// +ui:type=TextArea
					query: string & !=""
					// +usage=Seconds to wait for an answer
					// +ui:advanced
					// +ui:label=Timeout
					timeout?: int & >0
				}
			}) | close({
				// +ui:label=Datadog
				datadog: {
					// +usage=A Datadog metrics query, reading arguments as {{args.service}}
					// +ui:label=Query
					// +ui:type=TextArea
					query: string & !=""
					// +usage=How to reduce the series to one value: avg, min, max, sum, last, percentile, mean, l2norm or area. Default: last
					// +ui:advanced
					// +ui:label=Aggregator
					aggregator?: "avg" | "min" | "max" | "sum" | "last" | "percentile" | "mean" | "l2norm" | "area"
					// +usage=A Secret in the namespace holding api-key and app-key. Default: the datadog Secret in Argo Rollouts' own namespace
					// +ui:label=Secret
					// +ui:optionsFrom=secrets
					secret?: string & !=""
				}
			}) | close({
				// +ui:label=Web
				web: {
					// +usage=The URL to call, reading arguments as {{args.service}}
					// +ui:label=URL
					// +ui:placeholder=https://shop.example.com/healthz
					url: =~"^https?://"
					// +ui:label=Method
					method?: "GET" | "POST" | "PUT"
					// +usage=Where in the JSON answer the result is, such as {$.status}. Default: the whole answer
					// +ui:label=JSON Path
					jsonPath?: string
					// +usage=Headers to send. Put a token in an argument from a Secret, and read it here as {{args.token}}
					// +ui:label=Headers
					// +ui:rowKey=key
					headers?: [...{
						// +ui:label=Name
						key: string & !=""
						// +ui:label=Value
						value: string
					}]
					// +usage=Body to send with POST or PUT
					// +ui:advanced
					// +ui:label=Body
					// +ui:type=TextArea
					body?: string
					// +usage=Seconds to wait for an answer
					// +ui:advanced
					// +ui:label=Timeout Seconds
					timeoutSeconds?: int & >0
					// +usage=Skip verifying the server's certificate
					// +ui:advanced
					// +ui:label=Insecure
					insecure?: bool
				}
			})
		}] & [_, ...]
	}
}
