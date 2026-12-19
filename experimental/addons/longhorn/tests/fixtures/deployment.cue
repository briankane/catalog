// A minimal Deployment component, for traits that patch another trait's outputs.
deployment: {
	type: "component"
	attributes: workload: {
		definition: {apiVersion: "apps/v1", kind: "Deployment"}
		type: "deployments.apps"
	}
}

template: output: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	spec: template: spec: containers: [{name: context.name, image: "nginx:1.29"}]
}
