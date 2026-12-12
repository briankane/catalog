"canary-traffic": {
	type:        "trait"
	description: "Deprecated: kept for the canary-rollout-istio addon. A Service, a VirtualService and a DestinationRule with a subset for the component's revision, as 1.0.2 rendered them."
	labels: "custom.definition.oam.dev/deprecated": "true"
	attributes: {
		appliesToWorkloads: ["deployments.apps"]
		podDisruptive: true
	}
}

template: {
	outputs: service: {
		apiVersion: "v1"
		kind:       "Service"
		metadata: name: context.name
		spec: {
			selector: "app.oam.dev/component": context.name
			ports: [
				for p in parameter.port {
					port:       p
					targetPort: p
				},
			]
			type: "ClusterIP"
		}
	}

	outputs: virtualService: {
		apiVersion: "networking.istio.io/v1alpha3"
		kind:       "VirtualService"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			hosts: [context.name]
			http: [{route: [{destination: {
				host: context.name
				port: number: parameter.port[0]
			}}]}]
		}
	}

	outputs: destinationRule: {
		apiVersion: "networking.istio.io/v1alpha3"
		kind:       "DestinationRule"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			host: context.name
			subsets: [{
				name: context.revision
				labels: "service.istio.io/canonical-name": context.revision
			}]
		}
	}

	parameter: {
		// +usage=The component's port, which the Service and the route use
		port: [int]
	}
}
