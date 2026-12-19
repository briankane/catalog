// A minimal StatefulSet component with a claim template, for the status of a trait that renders no outputs of its own.
statefulset: {
	type: "component"
	attributes: workload: {
		definition: {apiVersion: "apps/v1", kind: "StatefulSet"}
		type: "statefulsets.apps"
	}
}

template: output: {
	apiVersion: "apps/v1"
	kind:       "StatefulSet"
	spec: {
		template: spec: containers: [{name: context.name, image: "postgres:17"}]
		volumeClaimTemplates: [{metadata: name: "data", spec: {storageClassName: "longhorn", resources: requests: storage: "20Gi"}}]
	}
}
