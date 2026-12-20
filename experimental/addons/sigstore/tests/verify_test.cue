import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/test"
)

_v: {
	definition: "sigstore/v1alpha1/verify"
	context: namespace: "payments"
	parameter: {images: *["ghcr.io/acme/api:1.4.0", "ghcr.io/acme/worker:1.4.0"] | _, policy: *"platform-signed" | string}
}

_job: "sigstore-verify-\(strings.SliceRunes(hex.Encode(sha256.Sum256("payments/platform-signed/test-step-id")), 0, 10))"

_existing: {
	_status: {...}
	out: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: {name: _job, namespace: "payments"}
		spec: template: spec: {restartPolicy: "Never", containers: [{name: "verify", image: "alpine/k8s:1.35.10"}]}
		status: _status
	}
}

"runs the tester in a Job in the Application's namespace, pinned and checked by digest": test.#WorkflowStepExec & _v & {
	expect: {
		phase:   "running"
		message: "Checking ghcr.io/acme/api:1.4.0, ghcr.io/acme/worker:1.4.0 against image policy platform-signed"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {name: _job, namespace: "payments", labels: "sigstore.oam.dev/verify": "test-step"}
			spec: {
				backoffLimit:            0
				activeDeadlineSeconds:   600
				ttlSecondsAfterFinished: 3600
				template: spec: {
					restartPolicy: "Never"
					securityContext: {runAsNonRoot: true, runAsUser: 65534}
					containers: [{
						image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
						env: [
							{name: "HOME", value: "/tmp"},
							{name: "POLICY", value: "platform-signed"},
							{name: "IMAGES", value: "ghcr.io/acme/api:1.4.0 ghcr.io/acme/worker:1.4.0"},
							{name: "TESTER_URL", value: "https://github.com/sigstore/policy-controller/releases/download"},
						] @exact()
						command: ["sh", "-c", =~"aarch64\\) arch=arm64; sum=619028e26b5a0643ca640ab1b406adbd120ca320298cf9731b106fc22ec120d8"]
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
					}]
				}
			}
		}]
	}
}

"checks the tester's checksum for amd64 too, and fails before running one that differs": test.#WorkflowStepExec & _v & {
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _job, spec: template: spec: containers: [{
		command: [_, _, =~"x86_64\\) arch=amd64; sum=bf9cd8d21dd17c2c1e890ee540ae19d36021d8d805db9c7754b391c405a41437" & =~"sha256sum -c - >/dev/null \\|\\| \\{ echo \"the tester downloaded from \\$TESTER_URL doesn't match v0.15.1's checksum\"; exit 2; \\}"]
	}]}]
}

"reads the policy, and its trust root when it names one, as the pod's own account": test.#WorkflowStepExec & _v & {
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _job, spec: template: spec: containers: [{
		command: [_, _, =~"kubectl get clusterimagepolicies.v1beta1.policy.sigstore.dev \"\\$POLICY\" -o yaml >/tmp/policy.yaml" & =~"kubectl get trustroots.policy.sigstore.dev \"\\$root\" -o yaml >/tmp/trustroot.yaml"]
	}]}]
}

"timeout and a mirror reach the Job": test.#WorkflowStepExec & _v & {
	parameter: {timeout: "1h30m", testerURL: "https://mirror.example.com/policy-controller"}
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _job, spec: {
		activeDeadlineSeconds: 5400
		template: spec: containers: [{env: [_, _, _, {name: "TESTER_URL", value: "https://mirror.example.com/policy-controller"}]}]
	}}]
}

"waits while the Job runs, starting no second one": test.#WorkflowStepExec & _v & {
	resources: [(_existing & {_status: active: 1}).out]
	expect: {
		phase:   "running"
		message: "Checking ghcr.io/acme/api:1.4.0, ghcr.io/acme/worker:1.4.0 against image policy platform-signed"
		calls: "vela/kube": "#Apply"?: _|_
	}
}

"passes once every image passes": test.#WorkflowStepExec & _v & {
	resources: [(_existing & {_status: conditions: [{type: "Complete", status: "True"}]}).out]
	expect: {phase: "succeeded", message: "ghcr.io/acme/api:1.4.0, ghcr.io/acme/worker:1.4.0 pass image policy platform-signed"}
}

"fails when an image doesn't pass, naming the Job to read": test.#WorkflowStepExec & _v & {
	resources: [(_existing & {_status: conditions: [{type: "Failed", status: "True"}]}).out]
	expect: {phase: "failed", message: "ghcr.io/acme/api:1.4.0, ghcr.io/acme/worker:1.4.0: an image doesn't pass image policy platform-signed, or the check couldn't run: kubectl -n payments logs job/\(_job)"}
}

"refuses a step with no images": test.#WorkflowStepExec & _v & {
	parameter: images: []
	expect: {phase: "failed", message: "images lists no image to check: name the images the components deploy", calls: "vela/kube"?: "#Apply"?: _|_}
}
