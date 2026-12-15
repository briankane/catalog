// A webservice-like component for the trait's status tests: a Deployment whose pods carry the labels KubeVela's
// webservice gives them.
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
				metadata: labels: {"app.oam.dev/name": context.appName, "app.oam.dev/component": context.name}
				spec: containers: [{name: context.name, image: parameter.image}]
			}
		}
	}
	parameter: image: string
}
