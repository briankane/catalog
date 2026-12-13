import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/test"
)

// The step runs in the Application shop's workflow, in namespace shop, against a cluster holding trivy's report CRDs.
_icStep: {
	definition: "trivy-operator/v1alpha1/image-check"
	crds: ["crds"]
	context: {appName: "shop", namespace: "shop"}
	...
}

_ray:    "rayproject/ray:2.61.0"
_icUID:  "7c1d0e2f-0000-4000-8000-0000000000c1"
_appUID: "7c1d0e2f-0000-4000-8000-0000000000a1"

// _icName is the CronJob the step makes for the Application and its images.
_icName: {
	_images: [...string]
	out: "trivy-image-check-" + strings.SliceRunes(hex.Encode(sha256.Sum256("shop/" + strings.Join(_images, ","))), 0, 10)
}

// _icCluster answers the step's read of its Application and the CronJob's apply, so the reports can name the
// CronJob's UID, and its delete, which the test cluster would answer as not found.
_icCluster: {
	"vela/kube": {
		"#Read": {
			$params: value: kind: "Application"
			$returns: value: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", metadata: {name: "shop", namespace: "shop", uid: _appUID}}
		}
		"#Apply": [{
			$params: value: kind: "CronJob"
			$returns: value: {apiVersion: "batch/v1", kind: "CronJob", metadata: {namespace: "shop", uid: _icUID}}
		}]
		// A delete that succeeds returns nothing.
		"#Delete": [{$params: value: kind: "CronJob"}]
	}
}

// _icVulns is trivy's VulnerabilityReport for one container of the step's CronJob.
_icVulns: {
	_container: *"image-0" | string
	_uid:       *_icUID | string
	_critical:  *0 | int
	_high:      *0 | int
	out: {
		apiVersion: "aquasecurity.github.io/v1alpha1"
		kind:       "VulnerabilityReport"
		metadata: {
			name:      "cronjob-trivy-image-check-\(_container)-\(_critical)-\(_high)"
			namespace: "shop"
			labels: {
				"trivy-operator.resource.kind":      "CronJob"
				"trivy-operator.resource.namespace": "shop"
				"trivy-operator.container.name":     _container
			}
			ownerReferences: [{apiVersion: "batch/v1", kind: "CronJob", name: "trivy-image-check", uid: _uid, controller: true}]
		}
		report: {
			artifact: {repository: "rayproject/ray", tag: "2.61.0"}
			os: family: "ubuntu"
			registry: server: "index.docker.io"
			scanner: {name: "Trivy", vendor: "Aqua Security", version: "0.67.2"}
			summary: {criticalCount: _critical, highCount: _high, mediumCount: 0, lowCount: 0, unknownCount: 0}
			updateTimestamp: "2026-12-13T10:00:00Z"
			vulnerabilities: [
				for i, _ in [0, 0, 0, 0] if i < _critical {
					vulnerabilityID: "CVE-2026-100\(i)", severity: "CRITICAL", resource: "pyjwt", installedVersion: "2.12.1", fixedVersion: "2.14.0"
					title: "a flaw in pyjwt", publishedDate: "2026-01-01T00:00:00Z", lastModifiedDate: "2026-01-01T00:00:00Z"
				},
				for i, _ in [0, 0, 0, 0] if i < _high {
					vulnerabilityID: "CVE-2026-200\(i)", severity: "HIGH", resource: "anyio", installedVersion: "4.13.0", fixedVersion: "4.14.2"
					title: "a flaw in anyio", publishedDate: "2026-01-01T00:00:00Z", lastModifiedDate: "2026-01-01T00:00:00Z"
				},
			]
		}
	}
}

// _icSecrets is trivy's ExposedSecretReport for one container of the step's CronJob.
_icSecrets: {
	_container: *"image-0" | string
	_critical:  *0 | int
	out: {
		apiVersion: "aquasecurity.github.io/v1alpha1"
		kind:       "ExposedSecretReport"
		metadata: {
			name:      "cronjob-trivy-image-check-\(_container)-secrets"
			namespace: "shop"
			labels: {
				"trivy-operator.resource.kind":  "CronJob"
				"trivy-operator.container.name": _container
			}
			ownerReferences: [{apiVersion: "batch/v1", kind: "CronJob", name: "trivy-image-check", uid: _icUID, controller: true}]
		}
		report: {
			artifact: {repository: "rayproject/ray", tag: "2.61.0"}
			scanner: {name: "Trivy", vendor: "Aqua Security", version: "0.67.2"}
			summary: {criticalCount: _critical, highCount: 0, mediumCount: 0, lowCount: 0}
			updateTimestamp: "2026-12-13T10:00:00Z"
			secrets: [for i, _ in [0, 0, 0] if i < _critical {
				ruleID: "aws-access-key-id", severity: "CRITICAL", category: "AWS", title: "AWS Access Key ID", target: "/app/.env", match: "AWS_ACCESS_KEY_ID=*****"
			}]
		}
	}
}

"makes a suspended CronJob of the image, owned by the Application, and waits for trivy to scan it": test.#WorkflowStepExec & _icStep & {
	parameter: images: [_ray]
	mocks: "vela/kube": "#Read": _icCluster["vela/kube"]["#Read"]
	expect: {
		phase:   "running"
		message: "waiting for trivy to scan \(_ray)"
		calls: "vela/kube": {
			"#Apply": [{$params: value: {
				apiVersion: "batch/v1"
				kind:       "CronJob"
				metadata: {
					name:      (_icName & {_images: [_ray]}).out
					namespace: "shop"
					ownerReferences: [{apiVersion: "core.oam.dev/v1beta1", kind: "Application", name: "shop", uid: _appUID}]
				}
				spec: {
					suspend: true
					jobTemplate: spec: template: spec: {
						restartPolicy: "Never"
						containers: [{name: "image-0", image: _ray}] @exact()
					}
				}
			}}] @contains()
			"#Delete": [{$params: value: kind: "CronJob"}] @contains() @not()
		}
	}
}

"fails on a finding at failOn, naming the image and the worst IDs, and deletes the CronJob first": test.#WorkflowStepExec & _icStep & {
	parameter: images: [_ray]
	mocks: _icCluster
	resources: [(_icVulns & {_critical: 2, _high: 1}).out]
	expect: {
		phase:   "failed"
		message: "2 CRITICAL in \(_ray) (CVE-2026-1000, CVE-2026-1001)"
		calls: "vela/kube": "#Delete": [{$params: value: {kind: "CronJob", metadata: {name: (_icName & {_images: [_ray]}).out, namespace: "shop"}}}] @contains()
	}
}

"passes a clean image, and deletes the CronJob": test.#WorkflowStepExec & _icStep & {
	parameter: images: [_ray]
	mocks: _icCluster
	resources: [(_icVulns & {_high: 3}).out]
	expect: {
		phase:   "succeeded"
		message: "\(_ray): no findings at CRITICAL or above"
		calls: "vela/kube": "#Delete": [{$params: value: kind: "CronJob"}] @contains()
	}
}

"failOn HIGH counts HIGH and CRITICAL": test.#WorkflowStepExec & _icStep & {
	parameter: {images: [_ray], failOn: "HIGH"}
	mocks: _icCluster
	resources: [(_icVulns & {_high: 2}).out]
	expect: {phase: "failed", message: "2 HIGH in \(_ray) (CVE-2026-2000, CVE-2026-2001)"}
}

"onFindings warn passes with the findings": test.#WorkflowStepExec & _icStep & {
	parameter: {images: [_ray], onFindings: "warn"}
	mocks: _icCluster
	resources: [(_icVulns & {_critical: 1}).out]
	expect: {phase: "succeeded", message: "1 CRITICAL in \(_ray) (CVE-2026-1000)"}
}

"an exposed secret at failOn fails the step": test.#WorkflowStepExec & _icStep & {
	parameter: images: [_ray]
	mocks: _icCluster
	resources: [(_icVulns).out, (_icSecrets & {_critical: 1}).out]
	expect: {phase: "failed", message: "1 CRITICAL secret in \(_ray) (aws-access-key-id)"}
}

"waits for each image without a report yet": test.#WorkflowStepExec & _icStep & {
	parameter: images: [_ray, "ghcr.io/example/train:1.0"]
	mocks: _icCluster
	resources: [(_icVulns).out]
	expect: {
		phase:   "running"
		message: "waiting for trivy to scan ghcr.io/example/train:1.0"
		calls: "vela/kube": "#Delete": [{$params: value: kind: "CronJob"}] @contains() @not()
	}
}

"another CronJob's report is left out": test.#WorkflowStepExec & _icStep & {
	parameter: images: [_ray]
	mocks: _icCluster
	resources: [(_icVulns & {_uid: "7c1d0e2f-0000-4000-8000-0000000000c9", _critical: 4}).out]
	expect: {phase: "running", message: "waiting for trivy to scan \(_ray)"}
}

"imagePullSecrets go into the CronJob's pod, for trivy to pull with": test.#WorkflowStepExec & _icStep & {
	parameter: {images: [_ray], imagePullSecrets: ["registry-creds"]}
	mocks: _icCluster
	expect: calls: "vela/kube": "#Apply": [{$params: value: spec: jobTemplate: spec: template: spec: imagePullSecrets: [{name: "registry-creds"}] @exact()}] @contains()
}

"namespace puts the CronJob in another namespace": test.#WorkflowStepExec & _icStep & {
	parameter: {images: [_ray], namespace: "ml-team"}
	mocks: _icCluster
	expect: calls: "vela/kube": "#Apply": [{$params: value: metadata: namespace: "ml-team"}] @contains()
}

// _icScanJob is trivy's scan Job for the step's CronJob, killed at its deadline unless told otherwise.
_icScanJob: {
	_reason: *"DeadlineExceeded" | string
	apiVersion: "batch/v1"
	kind:       "Job"
	metadata: {
		name:      "scan-vulnerabilityreport-6d8c7f9b5"
		namespace: "trivy-system"
		labels: {
			"app.kubernetes.io/managed-by":      "trivy-operator"
			"trivy-operator.resource.kind":      "CronJob"
			"trivy-operator.resource.name":      (_icName & {_images: [_ray]}).out
			"trivy-operator.resource.namespace": "shop"
		}
	}
	spec: {activeDeadlineSeconds: 300, backoffLimit: 0}
	status: conditions: [{type: "Failed", status: "True", reason: _reason}]
}

"fails, naming the scan Job, when trivy's scan timed out, and deletes the CronJob": test.#WorkflowStepExec & _icStep & {
	parameter: images: [_ray]
	mocks: _icCluster & {"vela/kube": "#List": [
		{$params: resource: kind: "Job", $returns: values: items: [_icScanJob]},
		{$params: resource: kind: "Event", $returns: values: items: []},
	]}
	expect: {
		phase:   "failed"
		message: "trivy's scan of \(_ray) timed out after 5m (Job scan-vulnerabilityreport-6d8c7f9b5 in trivy-system): raise the addon's scanJobTimeout"
		calls: "vela/kube": "#Delete": [{$params: value: kind: "CronJob"}] @contains()
	}
}

"fails at once where trivy scans in filesystem mode, which never scans a CronJob": test.#WorkflowStepExec & _icStep & {
	parameter: images: [_ray]
	mocks: _icCluster & {"vela/kube": "#List": [
		{$params: resource: kind: "ConfigMap", $returns: values: items: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {name: "trivy-operator-trivy-config", namespace: "trivy-system", labels: "app.kubernetes.io/name": "trivy-operator"}
			data: "trivy.command": "filesystem"
		}]},
	]}
	expect: {
		phase:   "failed"
		message: "Trivy Operator scans in filesystem mode, which reads images from running Pods only, so it never scans an image before it runs: set the addon's scanMode to image to use this step"
		calls: "vela/kube": "#Delete": [{$params: value: kind: "CronJob"}] @contains()
	}
}

"waits while trivy's scan Job failed some other way, as trivy runs it again": test.#WorkflowStepExec & _icStep & {
	parameter: images: [_ray]
	mocks: _icCluster & {"vela/kube": "#List": [
		{$params: resource: kind: "Job", $returns: values: items: [_icScanJob & {_reason: "BackoffLimitExceeded"}]},
		{$params: resource: kind: "Event", $returns: values: items: []},
	]}
	expect: {phase: "running", message: "waiting for trivy to scan \(_ray)"}
}
