import (
	"list"
	"strings"
)

"alertmanager-config": {
	type:        "component"
	alias:       "Alertmanager Config"
	description: "An AlertmanagerConfig: where Alertmanager sends this namespace's alerts (Slack, a webhook, PagerDuty or email), with every URL, key and password read from a Secret, and how it groups and repeats them."
	attributes: {
		workload: {
			definition: {
				apiVersion: "monitoring.coreos.com/v1alpha1"
				kind:       "AlertmanagerConfig"
			}
			type: "alertmanagerconfigs.monitoring.coreos.com"
		}
		status: {
			// With the operator's StatusForConfigurationResources gate, each Alertmanager selecting the config reports
			// whether it took it, refusing one naming a Secret key that isn't there.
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
				_to: *context.output.spec.route.receiver | ""
				message: [
					if len(_no) > 0 {"Rejected by \(strings.Join(_no, "; "))"},
					if len(_yes) > 0 {"Routes \(context.namespace)'s alerts to \(_to), loaded by \(strings.Join(_yes, ", "))"},
					"Routes \(context.namespace)'s alerts to \(_to). No Alertmanager reports selecting it: check that the addon runs Alertmanager, or that the operator runs with StatusForConfigurationResources",
				][0]
				"""#
			details: #"""
				import "strings"

				receiver: *context.output.spec.route.receiver | ""
				receivers: strings.Join([for r in *context.output.spec.receivers | [] {r.name}], ",")
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "monitoring.coreos.com/v1alpha1"
		kind:       "AlertmanagerConfig"
		metadata: {
			name: context.name
			if parameter.monitorLabels != _|_ {labels: parameter.monitorLabels}
		}
		spec: {
			route: {
				receiver: parameter.route.receiver
				if parameter.route.groupBy != _|_ {groupBy: parameter.route.groupBy}
				if parameter.route.groupWait != _|_ {groupWait: parameter.route.groupWait}
				if parameter.route.groupInterval != _|_ {groupInterval: parameter.route.groupInterval}
				if parameter.route.repeatInterval != _|_ {repeatInterval: parameter.route.repeatInterval}
				if parameter.route.matchers != _|_ {
					matchers: [for m in parameter.route.matchers {name: m.label, value: m.value, matchType: m.match}]
				}
			}
			receivers: [for r in parameter.receivers {
				name: r.name
				if r.slack != _|_ {
					slackConfigs: [{
						apiURL: {name: r.slack.secret, key: r.slack.key}
						if r.slack.channel != _|_ {channel: r.slack.channel}
						sendResolved: parameter.sendResolved
					}]
				}
				if r.webhook != _|_ {
					webhookConfigs: [{
						urlSecret: {name: r.webhook.secret, key: r.webhook.key}
						sendResolved: parameter.sendResolved
					}]
				}
				if r.pagerduty != _|_ {
					pagerdutyConfigs: [{
						routingKey: {name: r.pagerduty.secret, key: r.pagerduty.key}
						sendResolved: parameter.sendResolved
					}]
				}
				if r.email != _|_ {
					emailConfigs: [{
						to:        r.email.to
						from:      r.email.from
						smarthost: r.email.smarthost
						if r.email.username != _|_ {authUsername: r.email.username}
						if r.email.username != _|_ if r.email.passwordSecret != _|_ {
							authPassword: {name: r.email.passwordSecret, key: r.email.passwordKey}
						}
						requireTLS:   r.email.requireTLS
						sendResolved: parameter.sendResolved
					}]
				}
			}]
		}
	}

	_names: [for r in parameter.receivers {r.name}]
	errs: [
		if len(_names) == 0 {"give at least one receiver"},
		if len(_names) > 0 if !list.Contains(_names, parameter.route.receiver) {"route.receiver \(parameter.route.receiver) isn't among the receivers: \(strings.Join(_names, ", "))"},
		for i, n in _names if list.Contains(list.Drop(_names, i+1), n) {"receivers has \(n) twice"},
		for r in parameter.receivers if len([for k in ["slack", "webhook", "pagerduty", "email"] if r[k] != _|_ {k}]) == 0 {
			"receiver \(r.name) sends nowhere: give it slack, webhook, pagerduty or email"
		},
		for r in parameter.receivers if r.email != _|_ if r.email.username != _|_ if r.email.passwordSecret == _|_ {
			"receiver \(r.name)'s email names a username but no passwordSecret"
		},
	]

	parameter: {
		// +usage=Where alerts go. Each receiver sends to one or more of Slack, a webhook, PagerDuty and email
		// +ui:label=Receivers
		// +ui:rowKey=name
		// +ui:itemLabel=name
		receivers: [...{
			// +usage=The receiver's name, which route.receiver names
			// +ui:label=Name
			// +ui:placeholder=team-slack
			name: =~"^[a-zA-Z0-9]([-a-zA-Z0-9_.]*[a-zA-Z0-9])?$"
			// +usage=Post to Slack through an incoming webhook, whose URL a Secret holds
			// +ui:label=Slack
			slack?: {
				// +usage=The Secret holding the webhook URL
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=Its key holding the URL. Default: url
				// +ui:label=Key
				key: *"url" | string
				// +usage=Channel to post to, such as #alerts, in place of the webhook's own
				// +ui:label=Channel
				// +ui:placeholder=#alerts
				channel?: string
			}
			// +usage=POST each notification as JSON to a URL a Secret holds
			// +ui:advanced
			// +ui:label=Webhook
			webhook?: {
				// +usage=The Secret holding the URL
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=Its key holding the URL. Default: url
				// +ui:label=Key
				key: *"url" | string
			}
			// +usage=Raise PagerDuty incidents through an Events API v2 integration, whose routing key a Secret holds
			// +ui:advanced
			// +ui:label=PagerDuty
			pagerduty?: {
				// +usage=The Secret holding the routing key
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=Its key holding the routing key. Default: routing-key
				// +ui:label=Key
				key: *"routing-key" | string
			}
			// +usage=Send email through an SMTP server
			// +ui:advanced
			// +ui:label=Email
			email?: {
				// +usage=Address to send to
				// +ui:label=To
				// +ui:placeholder=oncall@example.com
				to: =~"^[^@\\s]+@[^@\\s]+$"
				// +usage=Address to send from
				// +ui:label=From
				// +ui:placeholder=alertmanager@example.com
				from: =~"^[^@\\s]+@[^@\\s]+$"
				// +usage=The SMTP server, as host and port
				// +ui:label=SMTP Server
				// +ui:placeholder=smtp.example.com:587
				smarthost: =~"^[^\\s/]+:[0-9]+$"
				// +usage=Username to sign in to the server with, if it wants one
				// +ui:label=Username
				username?: string
				// +usage=With a username, the Secret holding its password
				// +ui:label=Password Secret
				// +ui:optionsFrom=secrets
				passwordSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=Its key holding the password. Default: password
				// +ui:label=Password Key
				passwordKey: *"password" | string
				// +usage=Insist on STARTTLS. Default: on
				// +ui:label=Require TLS
				requireTLS: *true | bool
			}
		}]
		// +usage=How this namespace's alerts reach the receivers. Alertmanager only routes alerts labelled with this namespace here
		// +ui:label=Route
		route: {
			// +usage=The receiver alerts go to
			// +ui:label=Receiver
			receiver: string
			// +usage=Labels whose values group alerts into one notification, such as alertname. Default: the Alertmanager's own
			// +ui:label=Group By
			groupBy?: [...string]
			// +usage=Only alerts whose labels match all of these. Default: every alert in the namespace
			// +ui:advanced
			// +ui:label=Matchers
			matchers?: [...{
				// +usage=The alert label to match, such as severity
				// +ui:label=Label
				label: string
				// +usage=How it matches: equal, not equal, matches the regex, or doesn't
				// +ui:label=Match
				// +ui:optionLabel==:Equals
				// +ui:optionLabel=!=:Not Equal
				// +ui:optionLabel==~:Matches
				// +ui:optionLabel=!~:Doesn't Match
				match: *"=" | "!=" | "=~" | "!~"
				// +usage=The value, or the regex
				// +ui:label=Value
				value: string
			}]
			// +usage=How long to wait for more alerts of a new group before the first notification, such as 30s
			// +ui:advanced
			// +ui:label=Group Wait
			groupWait?: =~"^[0-9]+(ms|s|m|h|d|w|y)$"
			// +usage=How long to wait before notifying about new alerts in a group already notified, such as 5m
			// +ui:advanced
			// +ui:label=Group Interval
			groupInterval?: =~"^[0-9]+(ms|s|m|h|d|w|y)$"
			// +usage=How long to wait before notifying again about an alert still firing, such as 4h
			// +ui:advanced
			// +ui:label=Repeat Interval
			repeatInterval?: =~"^[0-9]+(ms|s|m|h|d|w|y)$"
		}
		// +usage=Notify again when an alert stops firing
		// +ui:advanced
		// +ui:label=Send Resolved
		sendResolved: *true | bool
		// +usage=Labels on the AlertmanagerConfig, for an Alertmanager that picks up only configs carrying them
		// +ui:advanced
		// +ui:label=Monitor Labels
		monitorLabels?: [string]: string
	}
}
