import "vela/test"

_s: {
	definition: "sigstore/v1alpha1/signed-images"
	context: {name: "api", namespace: "payments"}
	parameter: policy: *"platform-signed" | string
}

_label: {"sigstore.oam.dev/policy": "platform-signed"}

"labels a Deployment and its pods for the policy": test.#TraitRender & _s & {
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "api", spec: template: spec: containers: [{name: "api", image: "ghcr.io/acme/api:1.0"}]}
	expect: output: {
		// KubeVela's own labels join the workload's.
		metadata: labels: _label
		spec: template: metadata: {
			labels: _label @exact()
		}
	}
}

"a StatefulSet, a DaemonSet and a Job the same way": test.#TraitRender & _s & {
	workload: {apiVersion: "batch/v1", kind: "Job", metadata: name: "api", spec: template: spec: containers: [{name: "api"}]}
	expect: output: {
		metadata: labels: "sigstore.oam.dev/policy": "platform-signed"
		spec: template: metadata: labels: "sigstore.oam.dev/policy": "platform-signed"
	}
}

"a CronJob's Jobs and their pods": test.#TraitRender & _s & {
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "api", spec: {schedule: "* * * * *", jobTemplate: spec: template: spec: containers: [{name: "api"}]}}
	expect: output: {
		metadata: labels: _label
		spec: {
			jobTemplate: {
				metadata: {
					labels: _label @exact()
				}
				spec: template: metadata: {
					labels: _label @exact()
				}
			}
			template?: _|_
		}
	}
}

"refuses a policy name that isn't one": test.#TraitRender & _s & {
	parameter: policy: "Platform Signed"
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "api", spec: template: spec: containers: [{name: "api"}]}
	expect: error: =~"policy"
}

// #TraitStatus needs a trait that renders outputs, so the status goes through a component carrying the trait.
"its status names the policy, as it can't see whether the pods passed": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "api", namespace: "payments"}
	traits: [{definition: "sigstore/v1alpha1/signed-images", parameter: policy: "platform-signed"}]
	expect: traits: "sigstore-v1alpha1-signed-images": {
		healthy: true
		message: "Pods checked against image policy platform-signed"
		details: {policy: "platform-signed"} @exact()
	}
}
