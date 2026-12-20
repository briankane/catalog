import "vela/test"

_t: {
	definition: "dragonfly/v1alpha1/preheat-images"
	context: {name: "api", namespace: "shop"}
}

_deployment: workload: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "api"
	spec: template: spec: {
		initContainers: [{name: "migrate", image: "ghcr.io/acme/migrate:1.4.0"}, {name: "warm", image: "ghcr.io/acme/api:1.4.0"}]
		containers: [{name: "api", image: "ghcr.io/acme/api:1.4.0"}, {name: "proxy", image: "envoyproxy/envoy:v1.31"}]
	}
}

// Named for the component and a hash of what it preheats.
_n: =~"^api-preheat-[0-9a-f]{10}$"

"a Job preheating each image the pods use once, init containers too, the token from a Secret by reference": test.#TraitRender & _t & _deployment & {
	expect: {
		output: spec: template: spec: containers: [{image: "ghcr.io/acme/api:1.4.0"}, {image: "envoyproxy/envoy:v1.31"}]
		outputs: preheat: {
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {
				name: _n
				labels: "dragonfly.oam.dev/preheat": "true"
				finalizers: ["foregroundDeletion"]
			}
			spec: {
				backoffLimit:          2
				activeDeadlineSeconds: 1860
				ttlSecondsAfterFinished?: _|_
				template: {
					metadata: labels: {"dragonfly.oam.dev/preheat": "true"} @exact()
					spec: {
						restartPolicy: "Never"
						securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"} @exact()
						containers: [{
							name:  "preheat"
							image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
							command: ["sh", "-c", =~"/oapi/v1/jobs"]
							env: [
								{name: "MANAGER", value: "http://dragonfly-manager.dragonfly-system.svc:8080"},
								{name: "BODIES", value: "{\"type\":\"preheat\",\"args\":{\"type\":\"image\",\"url\":\"https://ghcr.io/v2/acme/migrate/manifests/1.4.0\",\"scope\":\"all_seed_peers\"}}\n{\"type\":\"preheat\",\"args\":{\"type\":\"image\",\"url\":\"https://ghcr.io/v2/acme/api/manifests/1.4.0\",\"scope\":\"all_seed_peers\"}}\n{\"type\":\"preheat\",\"args\":{\"type\":\"image\",\"url\":\"https://registry-1.docker.io/v2/envoyproxy/envoy/manifests/v1.31\",\"scope\":\"all_seed_peers\"}}"},
								{name: "TIMEOUT", value: "1800"},
								{name: "AUTH", valueFrom: secretKeyRef: {name: "dragonfly-preheat", key: "authorization"}},
							] @exact()
							securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]} @exact()
						}] @exact()
					}
				}
			}
		}
	}
}

"a CronJob's images, from its job template": test.#TraitRender & _t & {
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "api", spec: jobTemplate: spec: template: spec: containers: [{name: "a", image: "busybox:1.37"}]}
	expect: outputs: preheat: spec: template: spec: containers: [{env: [{}, {value: "{\"type\":\"preheat\",\"args\":{\"type\":\"image\",\"url\":\"https://registry-1.docker.io/v2/library/busybox/manifests/1.37\",\"scope\":\"all_seed_peers\"}}"}, {}, {}]}]
}

"every node, a platform and a timeout": test.#TraitRender & _t & _deployment & {
	parameter: {scope: "all-peers", platform: "linux/arm64", timeout: "10m"}
	expect: outputs: preheat: {
		metadata: name: _n & !="api-preheat-86d6a2c088"
		spec: {
			activeDeadlineSeconds: 660
			template: spec: containers: [{env: [{}, {value: =~"\"scope\":\"all_peers\",\"platform\":\"linux/arm64\""}, {value: "600"}, {}]}]
		}
	}
}

"another image is another Job": test.#TraitRender & _t & {
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "api", spec: template: spec: containers: [{name: "api", image: "ghcr.io/acme/api:1.5.0"}]}
	expect: outputs: preheat: metadata: name: _n & !="api-preheat-86d6a2c088"
}

"refuses a scope it doesn't know": test.#TraitRender & _t & _deployment & {
	parameter: scope: "everywhere"
	expect: error: =~"everywhere"
}

_status: test.#TraitStatus & _t & _deployment & {parameter: scope: "all-seed-peers"}
_obj: {metadata: {name: "api-preheat-86d6a2c088", namespace: "shop"}}

"healthy once the Job has succeeded": _status & {
	observed: outputs: preheat: _obj & {status: succeeded: 1}
	expect: {
		healthy: true
		message: "Images preheated to all-seed-peers"
		details: {job: "api-preheat-86d6a2c088", scope: "all-seed-peers"}
	}
}

"waits while it runs": _status & {
	observed: outputs: preheat: _obj & {status: active: 1}
	expect: {healthy: false, message: "Preheating the images to all-seed-peers"}
}

"says why it failed and where to look": _status & {
	observed: outputs: preheat: _obj & {status: conditions: [{type: "Failed", status: "True", reason: "DeadlineExceeded"}]}
	expect: {
		healthy: false
		message: "Preheating failed (DeadlineExceeded): kubectl -n shop logs job/api-preheat-86d6a2c088. A Job that never starts lacks the Secret dragonfly-preheat in shop"
	}
}

"waits before the Job exists": _status & {
	observed: {}
	expect: {healthy: false, message: "Preheating the images to all-seed-peers"}
}

"the trait's Job retries refused connections and fails on any failed call": test.#TraitRender & _t & _deployment & {
	expect: outputs: preheat: spec: template: spec: containers: [{command: ["sh", "-c", =~"set -euo pipefail" & =~"--retry-connrefused" & =~#"\[ -n "\$id" \] && \[ "\$id" != null \]"#]}]
}
