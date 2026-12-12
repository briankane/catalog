// A webservice-like component for the trait tests: a Deployment, and with ports, the Service KubeVela's webservice
// exposes them through, under the same output name.
webservice: {
	type: "component"
	attributes: workload: {
		definition: {apiVersion: "apps/v1", kind: "Deployment"}
		type: "deployments.apps"
	}
	attributes: status: healthPolicy: "isHealth: true"
}

template: {
	output: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: context.name
		spec: {
			selector: matchLabels: "app.oam.dev/component": context.name
			template: {
				metadata: labels: "app.oam.dev/component": context.name
				spec: containers: [{name: context.name, image: parameter.image}]
			}
		}
	}
	if parameter.port != _|_ {
		outputs: webserviceExpose: {
			apiVersion: "v1"
			kind:       "Service"
			metadata: name: context.name
			spec: {
				selector: "app.oam.dev/component": context.name
				ports: [{port: parameter.port, targetPort: parameter.port, name: "port-\(parameter.port)"}]
			}
		}
	}
	parameter: {
		image: string
		port?: int
	}
}
