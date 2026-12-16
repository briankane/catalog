import "strings"

logs: {
	type:        "trait"
	description: "Picks how the fluent-bit addon's agents read a component's logs: a parser, lines to drop by level or path before any output sees them, or none collected at all."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		// Annotations on the pod template, so the pods roll.
		podDisruptive: true
	}
}

template: {
	_annotations: {
		if parameter.exclude {"fluentbit.io/exclude": "true"}
		if !parameter.exclude {
			if parameter.parser != _|_ {"fluentbit.io/parser": parameter.parser}
			if parameter.drop != _|_ {
				if parameter.drop.levels != _|_ {"fluent-bit.addons.oam.dev/drop-levels": strings.Join([for l in parameter.drop.levels {strings.ToLower(l)}], ",")}
				if parameter.drop.paths != _|_ {"fluent-bit.addons.oam.dev/drop-paths": strings.Join(parameter.drop.paths, ",")}
			}
		}
	}
	_pod: metadata: annotations: _annotations

	patch: {
		if context.output.kind == "CronJob" {
			spec: jobTemplate: spec: template: _pod
		}
		if context.output.kind != "CronJob" {
			spec: template: _pod
		}
	}

	parameter: {
		// +usage=Parse each line with this parser, merging its fields into the record: json, logfmt, nginx or apache2 (their access logs), or syslog-rfc5424. A JSON line is parsed without one
		// +ui:label=Parser
		// +ui:optionLabel=json:JSON
		// +ui:optionLabel=logfmt:logfmt
		// +ui:optionLabel=nginx:NGINX
		// +ui:optionLabel=apache2:Apache
		// +ui:optionLabel=syslog-rfc5424:Syslog (RFC 5424)
		parser?: "json" | "logfmt" | "nginx" | "apache2" | "syslog-rfc5424"
		// +usage=Drop these lines before any output sees them, the platform's included
		// +ui:label=Drop
		drop?: {
			// +usage=Lines whose level field is one of these, in any case, such as debug. The level is read once a line is parsed
			// +ui:label=Levels
			// +ui:placeholder=debug
			levels?: [...=~"^[A-Za-z]+$"]
			// +usage=Lines with one of these paths, such as /healthz: a parsed path starting with it, or a line containing it
			// +ui:label=Paths
			// +ui:placeholder=/healthz
			paths?: [...=~"^/[-A-Za-z0-9/_.]*$"]
		}
		// +usage=Collect none of the component's logs
		// +ui:label=Exclude
		exclude: *false | bool
	}
}
