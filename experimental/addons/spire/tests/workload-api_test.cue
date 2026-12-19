import "vela/test"

_w: {
	definition: "spire/v1alpha1/workload-api"
	context: {name: "api", namespace: "payments"}
}

_deployment: workload: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "api"
	spec: template: spec: containers: [{name: "api", image: "shop:1.0"}, {name: "proxy", image: "envoy:1.0"}]
}

_mounted: {
	metadata: labels: {"spire.oam.dev/workload-api": "true"} @exact()
	spec: {
		volumes: [{name: "spiffe-workload-api", csi: {driver: "csi.spiffe.io", readOnly: true}}] @exact()
		containers: [{
			name: "api"
			env: [{name: "SPIFFE_ENDPOINT_SOCKET", value: "unix:///spiffe-workload-api/spire-agent.sock"}]
			volumeMounts: [{name: "spiffe-workload-api", mountPath: "/spiffe-workload-api", readOnly: true}]
		}, {
			name: "proxy"
			env: [{name: "SPIFFE_ENDPOINT_SOCKET", value: "unix:///spiffe-workload-api/spire-agent.sock"}]
			volumeMounts: [{name: "spiffe-workload-api", mountPath: "/spiffe-workload-api", readOnly: true}]
		}]
	}
}

"mounts the Workload API in every container of a Deployment, and marks its pods": test.#TraitRender & _w & _deployment & {
	expect: output: spec: template: _mounted
}

"a StatefulSet": test.#TraitRender & _w & {
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "api", spec: template: spec: containers: [{name: "api"}]}
	expect: output: spec: template: {
		metadata: labels: "spire.oam.dev/workload-api": "true"
		spec: volumes: [{name: "spiffe-workload-api"}]
	}
}

"a DaemonSet": test.#TraitRender & _w & {
	workload: {apiVersion: "apps/v1", kind: "DaemonSet", metadata: name: "api", spec: template: spec: containers: [{name: "api"}]}
	expect: output: spec: template: spec: containers: [{name: "api", volumeMounts: [{mountPath: "/spiffe-workload-api"}]}]
}

"a Job": test.#TraitRender & _w & {
	workload: {apiVersion: "batch/v1", kind: "Job", metadata: name: "api", spec: template: spec: containers: [{name: "api"}]}
	expect: output: spec: template: metadata: labels: "spire.oam.dev/workload-api": "true"
}

"a CronJob, in its job template": test.#TraitRender & _w & {
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "api", spec: jobTemplate: spec: template: spec: containers: [{name: "api"}]}
	expect: output: spec: {
		jobTemplate: spec: template: {
			metadata: labels: "spire.oam.dev/workload-api": "true"
			spec: {
				volumes: [{name: "spiffe-workload-api", csi: driver: "csi.spiffe.io"}]
				containers: [{name: "api", env: [{name: "SPIFFE_ENDPOINT_SOCKET"}]}]
			}
		}
		template?: _|_
	}
}

"only the containers named, at the path given": test.#TraitRender & _w & _deployment & {
	parameter: {containers: ["proxy"], mountPath: "/run/spiffe"}
	expect: output: spec: template: spec: containers: [{name: "api", env?: _|_, volumeMounts?: _|_}, {
		name: "proxy"
		env: [{name: "SPIFFE_ENDPOINT_SOCKET", value: "unix:///run/spiffe/spire-agent.sock"}]
		volumeMounts: [{name: "spiffe-workload-api", mountPath: "/run/spiffe", readOnly: true}]
	}]
}

"names the identity for a spiffe-id component to select": test.#TraitRender & _w & _deployment & {
	parameter: identity: "payments-api"
	expect: output: spec: template: metadata: labels: {"spire.oam.dev/workload-api": "true", "spire.oam.dev/identity": "payments-api"} @exact()
}

"refuses a container the workload doesn't have": test.#TraitRender & _w & _deployment & {
	parameter: containers: ["sidecar"]
	expect: error: =~"containers names sidecar, which the workload doesn't have: it has api, proxy"
}

"refuses a relative mount path": test.#TraitRender & _w & _deployment & {
	parameter: mountPath: "spiffe"
	expect: error: =~"spiffe"
}

// #TraitStatus needs a trait that renders outputs, so the status goes through a component carrying the trait.
_carrying: {
	definition: "fixtures/deployment"
	context: {name: "api", namespace: "payments"}
}

"the status says where the socket is and which identity the pods get": test.#ComponentStatus & _carrying & {
	traits: [{definition: "spire/v1alpha1/workload-api", parameter: {}}]
	expect: traits: "spire-v1alpha1-workload-api": {
		healthy: true
		message: "Workload API at /spiffe-workload-api; identity for the pod's namespace and ServiceAccount"
		details: {socket: "unix:///spiffe-workload-api/spire-agent.sock"} @exact()
	}
}

"the status names a named identity": test.#ComponentStatus & _carrying & {
	traits: [{definition: "spire/v1alpha1/workload-api", parameter: {identity: "payments-api", mountPath: "/run/spiffe"}}]
	expect: traits: "spire-v1alpha1-workload-api": {
		message: "Workload API at /run/spiffe; identity payments-api where a spiffe-id component names it, else the one for the pod's namespace and ServiceAccount"
		details: {socket: "unix:///run/spiffe/spire-agent.sock", identity: "payments-api"} @exact()
	}
}
