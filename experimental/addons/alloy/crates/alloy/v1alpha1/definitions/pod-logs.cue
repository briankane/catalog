import (
	"list"
	"strings"
)

"pod-logs": {
	type:        "trait"
	description: "Sends the component's pod logs to Loki through the alloy addon's agents, read through the Kubernetes API. Installed when the addon runs logs.collect=selected."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		// A PodLogs beside the workload: the pods are untouched.
		podDisruptive: false
		// PodLogs has no status, so the trait is healthy once it is applied. The Alloy UI lists its targets. The job is read
		// from the PodLogs, its first relabeling, as status has no namespace to default it from.
		status: {
			customStatus: #"""
				message: "Logs from \(context.name)'s pods to Loki as job=\(context.outputs["pod-logs"].spec.relabelings[0].replacement)"
				"""#
			details: #"""
				import "strings"

				job: context.outputs["pod-logs"].spec.relabelings[0].replacement
				labels: strings.Join([for l in *parameter.labels | [] {"\(l.name)=\(l.value)"}], ",")
				"""#
		}
	}
}

template: {
	// Labels Alloy writes from the pod after every PodLogs relabeling, so a line always says where it came from.
	_reserved: ["namespace", "pod", "container", "app", "job", "cluster"]
	let Job = [if parameter.job != _|_ {parameter.job}, "\(context.namespace)/\(context.name)"][0]
	let Labels = [if parameter.labels != _|_ for l in parameter.labels {l}]

	errs: [
		for l in Labels if list.Contains(_reserved, l.name) {"labels: \(l.name) is set by Alloy from the pod, as are pod, container, app, job and cluster: name the job with job, and leave the rest to Alloy"},
	]

	outputs: "pod-logs": {
		apiVersion: "monitoring.grafana.com/v1alpha2"
		kind:       "PodLogs"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			selector: matchLabels: {
				"app.oam.dev/name":      context.appName
				"app.oam.dev/component": context.name
			}
			// The agents keep each PodLogs to its own namespace's pods whatever this says; it keeps them from tailing
			// any other.
			namespaceSelector: matchLabels: "kubernetes.io/metadata.name": context.namespace
			relabelings: [
				{action: "replace", targetLabel: "job", replacement: Job},
				for l in Labels {action: "replace", targetLabel: l.name, replacement: l.value},
				if parameter.containers != _|_ {
					action: "keep"
					sourceLabels: ["__meta_kubernetes_pod_container_name"]
					regex: strings.Join(parameter.containers, "|")
				},
			]
		}
	}

	parameter: {
		// +usage=Loki's job label for the lines. Default: the namespace and the component's name, as team-web/shop
		// +ui:label=Job
		// +ui:placeholder=team-web/shop
		job?: =~"^[^\"\\\\]+$"
		// +usage=Labels to add to every line, such as team=web. Alloy sets namespace, pod, container, app, job and cluster itself
		// +ui:label=Labels
		// +ui:rowKey=name
		// +ui:itemLabel=name
		labels?: [...{
			// +usage=Label name: letters, digits and underscores, not starting with a digit or two underscores
			// +ui:label=Name
			// +ui:placeholder=team
			name: =~"^[a-zA-Z][a-zA-Z0-9_]*$|^_[a-zA-Z0-9][a-zA-Z0-9_]*$"
			// +usage=Label value
			// +ui:label=Value
			// +ui:placeholder=web
			value: =~"^[^\"\\\\]*$"
		}]
		// +usage=Send only these containers' logs. Default: every container in the pods
		// +ui:label=Containers
		containers?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
	}
}
