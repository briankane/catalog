"istio-gateway": {
	type:        "trait"
	description: "Deprecated: use a gateway-api/v1alpha1/gateway with gatewayClassName istio and a gateway-api/v1alpha1/http-route. A classic Istio Gateway selecting pods labelled istio: ingressgateway, which the istio addon no longer installs, and a VirtualService routing it to the component, as 1.0.2 rendered them."
	labels: "custom.definition.oam.dev/deprecated": "true"
	attributes: {
		appliesToWorkloads: ["deployments.apps"]
		podDisruptive: true
	}
}

template: {
	outputs: gateway: {
		apiVersion: "networking.istio.io/v1alpha3"
		kind:       "Gateway"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			selector: istio: parameter.gateway
			servers: [{
				hosts: parameter.hosts
				port: {
					name:     "http"
					number:   80
					protocol: "HTTP"
				}
			}]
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
			gateways: [context.name]
			hosts: parameter.hosts
			http: [{
				match: [for i, u in parameter.match {uri: u}]
				route: [{destination: {
					host: context.name
					port: number: parameter.port
				}}]
			}]
		}
	}

	parameter: {
		// +usage=The host the Gateway and VirtualService answer for
		hosts: [string]
		// +usage=The istio label of the ingress gateway pods the Gateway selects. Default: ingressgateway
		gateway: *"ingressgateway" | string
		// +usage=URI matches routed to the component
		match: [...#uri]
		// +usage=The component's port the route sends traffic to
		port: int
	}

	#uri: {
		// +usage=An exact path
		exact?: string
		// +usage=A path prefix
		prefix?: string
	}
}
