import "vela/test"

_am: {
	definition: "../crates/prometheus/v1alpha1/definitions/alertmanager-config"
	context: {name: "shop-alerts", namespace: "shop"}
}

"a Slack receiver whose URL a Secret holds, as the route's": test.#ComponentRender & _am & {
	parameter: {
		receivers: [{name: "team-slack", slack: {secret: "slack-webhook", channel: "#shop-alerts"}}]
		route: {receiver: "team-slack", groupBy: ["alertname"]}
	}
	expect: output: {
		apiVersion: "monitoring.coreos.com/v1alpha1"
		kind:       "AlertmanagerConfig"
		metadata: name: "shop-alerts"
		spec: {
			route: {receiver: "team-slack", groupBy: ["alertname"]} @exact()
			receivers: [{
				name: "team-slack"
				slackConfigs: [{apiURL: {name: "slack-webhook", key: "url"} @exact(), channel: "#shop-alerts", sendResolved: true}] @exact()
				webhookConfigs?:   _|_
				pagerdutyConfigs?: _|_
				emailConfigs?:     _|_
			}] @exact()
		} @exact()
	}
}

"webhook, PagerDuty and email, each by Secret, with matchers and timings": test.#ComponentRender & _am & {
	parameter: {
		receivers: [
			{name: "hook", webhook: secret: "hook-url"},
			{name: "pager", pagerduty: secret: "pd"},
			{name: "mail", email: {to: "oncall@example.com", from: "am@example.com", smarthost: "smtp.example.com:587", username: "am", passwordSecret: "smtp"}},
		]
		route: {
			receiver: "pager"
			matchers: [{label: "severity", value: "critical"}, {label: "team", match: "=~", value: "shop|orders"}]
			groupWait:      "30s"
			groupInterval:  "5m"
			repeatInterval: "4h"
		}
		sendResolved: false
	}
	expect: output: spec: {
		route: {
			receiver: "pager"
			matchers: [{name: "severity", value: "critical", matchType: "="}, {name: "team", value: "shop|orders", matchType: "=~"}] @exact()
			groupWait:      "30s"
			groupInterval:  "5m"
			repeatInterval: "4h"
		}
		receivers: [
			{name: "hook", webhookConfigs: [{urlSecret: {name: "hook-url", key: "url"}, sendResolved: false}]},
			{name: "pager", pagerdutyConfigs: [{routingKey: {name: "pd", key: "routing-key"}, sendResolved: false}]},
			{name: "mail", emailConfigs: [{to: "oncall@example.com", from: "am@example.com", smarthost: "smtp.example.com:587", authUsername: "am", authPassword: {name: "smtp", key: "password"}, requireTLS: true, sendResolved: false}]},
		]
	}
}

"refuses a route to a receiver that isn't there": test.#ComponentRender & _am & {
	parameter: {receivers: [{name: "team-slack", slack: secret: "s"}], route: receiver: "pager"}
	expect: error: =~"route.receiver pager isn't among the receivers: team-slack"
}

"refuses a receiver that sends nowhere": test.#ComponentRender & _am & {
	parameter: {receivers: [{name: "void"}], route: receiver: "void"}
	expect: error: =~"receiver void sends nowhere"
}

"refuses two receivers of one name": test.#ComponentRender & _am & {
	parameter: {receivers: [{name: "a", slack: secret: "s"}, {name: "a", webhook: secret: "w"}], route: receiver: "a"}
	expect: error: =~"receivers has a twice"
}

"refuses an email username without its password Secret": test.#ComponentRender & _am & {
	parameter: {receivers: [{name: "mail", email: {to: "a@example.com", from: "b@example.com", smarthost: "smtp.example.com:587", username: "am"}}], route: receiver: "mail"}
	expect: error: =~"receiver mail's email names a username but no passwordSecret"
}

"refuses no receivers": test.#ComponentRender & _am & {
	parameter: {receivers: [], route: receiver: "x"}
	expect: error: =~"give at least one receiver"
}

"the status names the namespace and the receiver": test.#ComponentStatus & _am & {
	parameter: {receivers: [{name: "team-slack", slack: secret: "s"}], route: receiver: "team-slack"}
	observed: output: status: bindings: [{group: "monitoring.coreos.com", resource: "alertmanagers", name: "prometheus-alertmanager", namespace: "monitoring", conditions: [{type: "Accepted", status: "True", lastTransitionTime: "2026-12-11T10:00:00Z"}]}]
	expect: {
		healthy: true
		message: "Routes its namespace's alerts to team-slack, loaded by Alertmanager monitoring/prometheus-alertmanager"
		details: {receiver: "team-slack", receivers: "team-slack"}
	}
}

"unhealthy when Alertmanager can't find the Secret's key": test.#ComponentStatus & _am & {
	parameter: {receivers: [{name: "team-slack", slack: secret: "s"}], route: receiver: "team-slack"}
	observed: output: status: bindings: [{group: "monitoring.coreos.com", resource: "alertmanagers", name: "prometheus-alertmanager", namespace: "monitoring", conditions: [{type: "Accepted", status: "False", reason: "InvalidConfiguration", message: "failed to get secret key \"url\" from secret \"s\"", lastTransitionTime: "2026-12-11T10:00:00Z"}]}]
	expect: {
		healthy: false
		message: "Rejected by Alertmanager monitoring/prometheus-alertmanager: failed to get secret key \"url\" from secret \"s\""
	}
}
