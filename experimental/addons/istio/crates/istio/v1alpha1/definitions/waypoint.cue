waypoint: {
	type:        "component"
	description: "An Istio waypoint: a proxy in the namespace that the ambient mesh sends traffic through for HTTP routing and authorization. Components use it through the mesh trait's waypoint."
	attributes: {
		workload: {
			definition: {apiVersion: "gateway.networking.k8s.io/v1", kind: "Gateway"}
			type: "gateways.gateway.networking.k8s.io"
		}
		status: {
			healthPolicy: #"""
				_programmed: [for c in *context.output.status.conditions | [] if c.type == "Programmed" && c.status == "True" {c}]
				isHealth: len(_programmed) > 0
				"""#
			customStatus: #"""
				_labels: context.output.metadata.labels
				_programmed: [for c in *context.output.status.conditions | [] if c.type == "Programmed" {c}]
				message: [
					if len(_programmed) > 0 if _programmed[0].status == "True" {"Waypoint for \(_labels."istio.io/waypoint-for") traffic in \(context.output.metadata.namespace)"},
					if len(_programmed) > 0 if _programmed[0].status == "False" {"Not programmed: \(_programmed[0].message)"},
					"Waiting for Istio to program it: the istio-waypoint GatewayClass exists only with the addon's dataPlane ambient",
				][0]
				"""#
			details: #"""
				"for": context.output.metadata.labels."istio.io/waypoint-for"
				revision: context.output.metadata.labels."istio.io/rev"
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: {
			name:      context.name
			namespace: context.namespace
			labels: {
				"istio.io/waypoint-for": parameter["for"]
				"istio.io/rev":          parameter.revision
			}
		}
		spec: {
			gatewayClassName: "istio-waypoint"
			listeners: [{name: "mesh", port: 15008, protocol: "HBONE"}]
		}
	}

	parameter: {
		// +usage=What traffic it takes. service: traffic to the namespace's Services that use it. workload: traffic to pods addressed directly. all: both
		// +ui:label=For
		// +ui:optionLabel=service:Services
		// +ui:optionLabel=workload:Workloads
		// +ui:optionLabel=all:All
		"for": *"service" | "workload" | "all"
		// +usage=The revision tag whose control plane runs it: default, or canary while the addon runs a canary
		// +ui:label=Revision
		// +ui:optionLabel=default:Default
		// +ui:optionLabel=canary:Canary
		revision: *"default" | "canary"
	}
}
