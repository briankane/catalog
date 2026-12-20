import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/test"
)

_s: {
	definition: "dragonfly/v1alpha1/preheat"
	context: namespace: "shop"
}

// A preheat Job is named for the step and a hash of its session.
_name: "preheat-\(strings.SliceRunes(hex.Encode(sha256.Sum256("shop/test-step/test-step-id")), 0, 10))"

_r: {apiVersion: "batch/v1", kind: "Job", metadata: {name: _name, namespace: "shop"}}

_job: {
	_status: {...}
	mocks: "vela/kube": "#Apply": {$params: value: kind: "Job", $returns: value: status: _status}
}

"posts a preheat per image from a hardened Job, the token from a Secret by reference, and waits": test.#WorkflowStepExec & _s & {
	parameter: images: ["nginx:1.27", "ghcr.io/acme/api@sha256:\(strings.Repeat("a", 64))"]
	expect: {
		phase:   "running"
		message: "Preheating nginx:1.27, ghcr.io/acme/api@sha256:\(strings.Repeat("a", 64)) to all-seed-peers (Job \(_name))"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {
				name:      _name
				namespace: "shop"
				labels: "dragonfly.oam.dev/preheat": "true"
				annotations: "dragonfly.oam.dev/request": "{\"images\":[\"nginx:1.27\",\"ghcr.io/acme/api@sha256:\(strings.Repeat("a", 64))\"],\"scope\":\"all-seed-peers\",\"timeout\":\"30m\"}"
			}
			spec: {
				backoffLimit:            2
				activeDeadlineSeconds:   1860
				ttlSecondsAfterFinished: 3600
				template: {
					metadata: labels: "dragonfly.oam.dev/preheat": "true"
					spec: {
						restartPolicy: "Never"
						securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
						containers: [{
							image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
							command: ["sh", "-c", =~"/oapi/v1/jobs"]
							env: [
								{name: "MANAGER", value: "http://dragonfly-manager.dragonfly-system.svc:8080"},
								{name: "BODIES", value: "{\"type\":\"preheat\",\"args\":{\"type\":\"image\",\"url\":\"https://registry-1.docker.io/v2/library/nginx/manifests/1.27\",\"scope\":\"all_seed_peers\"}}\n{\"type\":\"preheat\",\"args\":{\"type\":\"image\",\"url\":\"https://ghcr.io/v2/acme/api/manifests/sha256:\(strings.Repeat("a", 64))\",\"scope\":\"all_seed_peers\"}}"},
								{name: "TIMEOUT", value: "1800"},
								{name: "AUTH", valueFrom: secretKeyRef: {name: "dragonfly-preheat", key: "authorization"}},
							] @exact()
							securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]} @exact()
						}]
					}
				}
			}
		}]
	}
}

_url: {
	image: string
	out: string
	t: test.#WorkflowStepExec & _s & {
		parameter: images: [image]
		expect: resources: [_r & {spec: template: spec: containers: [{env: [{}, {value: =~"\"url\":\"\(out)\""}, {}, {}]}]}]
	}
}

"a Docker Hub user's image keeps its namespace": (_url & {image: "bitnami/redis:7", out: "https://registry-1.docker.io/v2/bitnami/redis/manifests/7"}).t
"no tag reads as latest": (_url & {image: "busybox", out: "https://registry-1.docker.io/v2/library/busybox/manifests/latest"}).t
"docker.io named in full": (_url & {image: "docker.io/library/alpine:3.20", out: "https://registry-1.docker.io/v2/library/alpine/manifests/3.20"}).t
"a registry with a port and a nested path": (_url & {image: "registry.local:5000/team/app/api:v2", out: "https://registry.local:5000/v2/team/app/api/manifests/v2"}).t
"a tag and a digest: the digest wins": (_url & {image: "quay.io/acme/api:1.0@sha256:\(strings.Repeat("b", 64))", out: "https://quay.io/v2/acme/api/manifests/sha256:\(strings.Repeat("b", 64))"}).t
"localhost is a registry": (_url & {image: "localhost/api:1", out: "https://localhost/v2/api/manifests/1"}).t

"files, with the query parameters peers ignore, to every node, with a platform and a timeout": test.#WorkflowStepExec & _s & {
	parameter: {
		files: [{url: "https://bucket.s3.amazonaws.com/model.bin?X-Amz-Signature=abc", filteredQueryParams: ["X-Amz-Signature", "X-Amz-Date"]}]
		images: ["nginx:1.27"]
		scope:    "all-peers"
		platform: "linux/arm64"
		timeout:  "1h30m"
	}
	expect: resources: [_r & {spec: {
		activeDeadlineSeconds: 5460
		template: spec: containers: [{env: [{}, {value: "{\"type\":\"preheat\",\"args\":{\"type\":\"image\",\"url\":\"https://registry-1.docker.io/v2/library/nginx/manifests/1.27\",\"scope\":\"all_peers\",\"platform\":\"linux/arm64\"}}\n{\"type\":\"preheat\",\"args\":{\"type\":\"file\",\"url\":\"https://bucket.s3.amazonaws.com/model.bin?X-Amz-Signature=abc\",\"scope\":\"all_peers\",\"filtered_query_params\":\"X-Amz-Signature&X-Amz-Date\"}}"}, {value: "5400"}, {}]}]
	}}]
}

"one seed peer": test.#WorkflowStepExec & _s & {
	parameter: {images: ["nginx:1.27"], scope: "single-seed-peer"}
	expect: resources: [_r & {spec: template: spec: containers: [{env: [{}, {value: =~"\"scope\":\"single_seed_peer\""}, {}, {}]}]}]
}

"files alone name how many": test.#WorkflowStepExec & _s & {
	parameter: files: [{url: "https://example.com/a"}, {url: "https://example.com/b"}]
	expect: message: "Preheating 2 files to all-seed-peers (Job \(_name))"
}

"succeeds once the Job has": test.#WorkflowStepExec & _s & (_job & {_status: succeeded: 1}) & {
	parameter: images: ["nginx:1.27"]
	expect: {phase: "succeeded", message: "Preheated nginx:1.27 to all-seed-peers (Job \(_name))"}
}

"fails naming the Job's log": test.#WorkflowStepExec & _s & (_job & {_status: {failed: 3, conditions: [{type: "Failed", status: "True", reason: "BackoffLimitExceeded"}]}}) & {
	parameter: images: ["nginx:1.27"]
	expect: {phase: "failed", message: "Preheating nginx:1.27 failed (BackoffLimitExceeded): kubectl -n shop logs job/\(_name). A Job that never starts lacks the Secret dragonfly-preheat in shop"}
}

"keeps waiting while a pod retries": test.#WorkflowStepExec & _s & (_job & {_status: {failed: 1, active: 1}}) & {
	parameter: images: ["nginx:1.27"]
	expect: phase: "running"
}

"fails when the Job can't be made": test.#WorkflowStepExec & _s & {
	parameter: images: ["nginx:1.27"]
	mocks: "vela/kube": "#Apply": {$params: value: kind: "Job", $returns: err: "forbidden"}
	expect: {phase: "failed", message: "can't make the preheat Job shop/\(_name): forbidden"}
}

"refuses a step with nothing to fetch": test.#WorkflowStepExec & _s & {
	parameter: {}
	expect: {phase: "failed", message: "preheat needs images or files to fetch"}
}

"refuses a file that isn't http": test.#WorkflowStepExec & _s & {
	parameter: files: [{url: "s3://bucket/model.bin"}]
	expect: phase: "failed"
}

"refuses an image reference with spaces": test.#WorkflowStepExec & _s & {
	parameter: images: ["nginx 1.27"]
	expect: phase: "failed"
}

"refuses a timeout that isn't a duration": test.#WorkflowStepExec & _s & {
	parameter: {images: ["nginx"], timeout: "soon"}
	expect: phase: "failed"
}

// A NetworkPolicy controller can admit a new pod's address a moment after it starts, so the first calls may be
// refused; a call that fails must fail the Job, not post an empty job ID.
"the Job retries refused connections and fails on any failed call": test.#WorkflowStepExec & _s & {
	parameter: images: ["nginx:1.27"]
	expect: resources: [_r & {spec: template: spec: containers: [{command: ["sh", "-c", =~"set -euo pipefail" & =~"--retry-connrefused" & =~#"\[ -n "\$id" \] && \[ "\$id" != null \]"#]}]}]
}
