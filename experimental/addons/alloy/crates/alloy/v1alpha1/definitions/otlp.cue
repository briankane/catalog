import (
	"list"
	"strings"
)

otlp: {
	type:        "trait"
	description: "Points the component's OpenTelemetry SDK at the alloy addon's agent on its node, which adds the pod's Kubernetes attributes and forwards its traces. Installed when the addon runs traces."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch"]
		// Environment on the pod template, so the pods roll.
		podDisruptive: true
		// The trait writes nothing of its own, so it can't see the spans: the Alloy UI's otelcol.receiver.otlp component counts them.
		status: {
			customStatus: #"""
				message: "Sends traces over OTLP (\(*parameter.protocol | "grpc")) to the Alloy on each pod's node, as service \(*parameter.serviceName | context.name)"
				"""#
			details: #"""
				endpoint: "http://alloy.\(*parameter.alloyNamespace | "alloy").svc:\([if (*parameter.protocol | "grpc") == "grpc" {4317}, 4318][0])"
				service:  *parameter.serviceName | context.name
				"""#
		}
	}
}

template: {
	let Containers = [for c in context.output.spec.template.spec.containers {c.name}]
	let Port = [if parameter.protocol == "grpc" {4317}, 4318][0]

	errs: [if parameter.containers != _|_ for c in parameter.containers if !list.Contains(Containers, c) {
		"containers: \(context.name) has no container \(c); it has \(strings.Join(Containers, ", "))"
	}]

	patch: spec: template: spec: {
		// +patchKey=name
		containers: [for c in Containers if parameter.containers == _|_ || list.Contains(*parameter.containers | [], c) {
			name: c
			// +patchKey=name
			env: [
				{name: "OTEL_EXPORTER_OTLP_ENDPOINT", value: "http://alloy.\(parameter.alloyNamespace).svc:\(Port)"},
				{name: "OTEL_EXPORTER_OTLP_PROTOCOL", value: parameter.protocol},
				{name: "OTEL_SERVICE_NAME", value: *parameter.serviceName | context.name},
				{name: "OTEL_RESOURCE_ATTRIBUTES", value: "service.namespace=\(context.appName)"},
				// The agent forwards traces alone.
				{name: "OTEL_TRACES_EXPORTER", value: "otlp"},
				{name: "OTEL_METRICS_EXPORTER", value: "none"},
				{name: "OTEL_LOGS_EXPORTER", value: "none"},
			]
		}]
	}

	parameter: {
		// +usage=OTLP over gRPC, to port 4317, or HTTP, to 4318: whichever the app's SDK speaks
		// +ui:label=Protocol
		protocol: *"grpc" | "http/protobuf"
		// +usage=The service name the traces carry. Default: the component's name
		// +ui:label=Service Name
		serviceName?: =~"^[^,=]+$"
		// +usage=Only these containers. Default: every container in the pods
		// +ui:label=Containers
		containers?: [...string]
		// +usage=Namespace the alloy addon runs in
		// +ui:advanced
		// +ui:label=Alloy Namespace
		// +ui:placeholder=alloy
		alloyNamespace: *"alloy" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
