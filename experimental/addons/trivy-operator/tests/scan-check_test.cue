import "vela/test"

// The step runs in the Application shop's workflow, in namespace shop, against a cluster holding trivy's report CRDs.
_step: {
	definition: "trivy-operator/v1alpha1/scan-check"
	crds: ["crds"]
	context: {appName: "shop", namespace: "shop"}
	...
}

// _app answers the step's read of its own Application, reporting where each component landed. A mock, since the test
// cluster has no Application CRD.
_app: {
	_services: [...{...}]
	out: "vela/kube": "#Read": {
		$params: value: kind: "Application"
		$returns: value: {
			apiVersion: "core.oam.dev/v1beta1"
			kind:       "Application"
			metadata: {name: "shop", namespace: "shop"}
			status: services: _services
		}
	}
}

_web: [{name: "web", namespace: "shop", healthy: true}]

// _pod is one of a component's Pods, owned by its controller.
_pod: {
	_name:      string
	_component: *"web" | string
	_kind:      *"ReplicaSet" | string
	_owner:     string
	_uid:       string
	_image:     *"nginx:1.21" | string
	out: {
		apiVersion: "v1"
		kind:       "Pod"
		metadata: {
			name:      _name
			namespace: "shop"
			labels: {"app.oam.dev/name": "shop", "app.oam.dev/component": _component}
			if _kind != "" {
				ownerReferences: [{apiVersion: "apps/v1", kind: _kind, name: _owner, uid: _uid, controller: true}]
			}
		}
		spec: containers: [{name: _component, image: _image}]
	}
}

// _vulns is trivy's VulnerabilityReport for one container of a controller, with the counts given and an ID for each
// finding at CRITICAL and HIGH.
_vulns: {
	_name:      string
	_container: *"web" | string
	_owner:     string
	_uid:       string
	_kind:      *"ReplicaSet" | string
	_critical:  *0 | int
	_high:      *0 | int
	_medium:    *0 | int
	_low:       *0 | int
	out: {
		apiVersion: "aquasecurity.github.io/v1alpha1"
		kind:       "VulnerabilityReport"
		metadata: {
			name:      _name
			namespace: "shop"
			labels: {
				"trivy-operator.resource.kind":      _kind
				"trivy-operator.resource.name":      _owner
				"trivy-operator.resource.namespace": "shop"
				"trivy-operator.container.name":     _container
			}
			ownerReferences: [{apiVersion: "apps/v1", kind: _kind, name: _owner, uid: _uid, controller: true}]
		}
		report: {
			artifact: {repository: "library/nginx", tag: "1.21", digest: "sha256:2bcabc23b45489fb0885d69a06ba1d648aeda973fae7bb981bafbb884165e514"}
			os: family: "debian"
			registry: server: "index.docker.io"
			scanner: {name: "Trivy", vendor: "Aqua Security", version: "0.67.2"}
			summary: {criticalCount: _critical, highCount: _high, mediumCount: _medium, lowCount: _low, unknownCount: 0}
			updateTimestamp: "2026-12-13T10:00:00Z"
			vulnerabilities: [
				for i, _ in [0, 0, 0, 0, 0, 0] if i < _critical {_finding & {_id: "CVE-2026-100\(i)", _severity: "CRITICAL"}},
				for i, _ in [0, 0, 0, 0, 0, 0] if i < _high {_finding & {_id: "CVE-2026-200\(i)", _severity: "HIGH"}},
			]
		}
	}
}

_finding: {
	_id:              string
	_severity:        string
	vulnerabilityID:  _id
	severity:         _severity
	resource:         "openssl"
	installedVersion: "1.1.1n"
	fixedVersion:     "1.1.1w"
	title:            "a flaw in openssl"
	publishedDate:    "2026-01-01T00:00:00Z"
	lastModifiedDate: "2026-01-01T00:00:00Z"
}

// _secrets is trivy's ExposedSecretReport for one container of a controller.
_secrets: {
	_name:      string
	_container: *"web" | string
	_owner:     string
	_uid:       string
	_critical:  *0 | int
	out: {
		apiVersion: "aquasecurity.github.io/v1alpha1"
		kind:       "ExposedSecretReport"
		metadata: {
			name:      _name
			namespace: "shop"
			labels: {
				"trivy-operator.resource.kind":  "ReplicaSet"
				"trivy-operator.resource.name":  _owner
				"trivy-operator.container.name": _container
			}
			ownerReferences: [{apiVersion: "apps/v1", kind: "ReplicaSet", name: _owner, uid: _uid, controller: true}]
		}
		report: {
			artifact: {repository: "library/nginx", tag: "1.21"}
			scanner: {name: "Trivy", vendor: "Aqua Security", version: "0.67.2"}
			summary: {criticalCount: _critical, highCount: 0, mediumCount: 0, lowCount: 0}
			updateTimestamp: "2026-12-13T10:00:00Z"
			secrets: [for i, _ in [0, 0, 0] if i < _critical {
				ruleID: "aws-access-key-id", severity: "CRITICAL", category: "AWS", title: "AWS Access Key ID", target: "/app/.env", match: "AWS_ACCESS_KEY_ID=*****"
			}]
		}
	}
}

_webPod: (_pod & {_name: "web-7d9f-x2k4p", _owner: "web-7d9f", _uid: "6a4c0e1e-0000-4000-8000-000000000001"}).out
_webReport: {_name: *"replicaset-web-7d9f-web" | string, _owner: "web-7d9f", _uid: "6a4c0e1e-0000-4000-8000-000000000001"}

"a component with nothing at failOn or above passes, saying so": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [_webPod, (_vulns & _webReport & {_high: 1, _low: 3}).out]
	expect: {phase: "succeeded", message: "web: no findings at CRITICAL or above"}
}

"a component with findings at failOn fails the step, naming the counts, the image and the worst IDs": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [_webPod, (_vulns & _webReport & {_critical: 2, _high: 1}).out]
	expect: {phase: "failed", message: "web: 2 CRITICAL in nginx:1.21 (CVE-2026-1000, CVE-2026-1001)"}
}

"failOn HIGH counts HIGH and CRITICAL": test.#WorkflowStepExec & _step & {
	parameter: failOn: "HIGH"
	mocks: (_app & {_services: _web}).out
	resources: [_webPod, (_vulns & _webReport & {_critical: 1, _high: 2, _medium: 4}).out]
	expect: {phase: "failed", message: "web: 1 CRITICAL, 2 HIGH in nginx:1.21 (CVE-2026-1000, CVE-2026-2000, CVE-2026-2001)"}
}

"failOn none never fails, and reports every count": test.#WorkflowStepExec & _step & {
	parameter: failOn: "none"
	mocks: (_app & {_services: _web}).out
	resources: [_webPod, (_vulns & _webReport & {_critical: 1, _low: 2}).out]
	expect: {phase: "succeeded", message: "web: 1 CRITICAL, 2 LOW in nginx:1.21 (CVE-2026-1000)"}
}

"onFindings warn passes with the same message": test.#WorkflowStepExec & _step & {
	parameter: onFindings: "warn"
	mocks: (_app & {_services: _web}).out
	resources: [_webPod, (_vulns & _webReport & {_critical: 2}).out]
	expect: {phase: "succeeded", message: "web: 2 CRITICAL in nginx:1.21 (CVE-2026-1000, CVE-2026-1001)"}
}

"an exposed secret at failOn fails the step": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [_webPod, (_vulns & _webReport).out, (_secrets & _webReport & {_name: "replicaset-web-7d9f-web", _critical: 1}).out]
	expect: {phase: "failed", message: "web: 1 CRITICAL secret in nginx:1.21 (aws-access-key-id)"}
}

"secrets false leaves exposed secrets out": test.#WorkflowStepExec & _step & {
	parameter: secrets: false
	mocks: (_app & {_services: _web}).out
	resources: [_webPod, (_vulns & _webReport).out, (_secrets & _webReport & {_name: "replicaset-web-7d9f-web", _critical: 1}).out]
	expect: {
		phase:   "succeeded"
		message: "web: no findings at CRITICAL or above"
		calls: "vela/kube": "#List": [{$params: resource: kind: "ExposedSecretReport"}] @contains() @not()
	}
}

"waits while a container has no report yet": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [_webPod]
	expect: {phase: "running", message: "waiting for trivy to scan web: ReplicaSet web-7d9f, container web"}
}

"waits while the component isn't deployed yet": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: []}).out
	expect: {phase: "running", message: "waiting for the Application to report where its components run"}
}

"waits for a named component the Application doesn't report yet": test.#WorkflowStepExec & _step & {
	parameter: component: "api"
	mocks: (_app & {_services: _web}).out
	expect: {phase: "running", message: "waiting for the Application to report where component api runs"}
}

"waits, saying why, where trivy's reports can't be read": test.#WorkflowStepExec & {
	definition: "trivy-operator/v1alpha1/scan-check"
	context: {appName: "shop", namespace: "shop"}
	mocks: (_app & {_services: _web}).out & {"vela/kube": "#List": [
		{$params: resource: kind: "VulnerabilityReport", $returns: err: "no matches for kind \"VulnerabilityReport\" in version \"aquasecurity.github.io/v1alpha1\""},
	]}
	resources: [_webPod]
	expect: {phase: "running", message: "waiting for trivy's VulnerabilityReports on local: no matches for kind \"VulnerabilityReport\" in version \"aquasecurity.github.io/v1alpha1\""}
}

"a Job's Pods are named, never waited on, as trivy reports a CronJob's against the CronJob": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [
		(_pod & {_name: "web-x9z2", _kind: "Job", _owner: "web", _uid: "6a4c0e1e-0000-4000-8000-000000000002"}).out,
	]
	expect: {phase: "succeeded", message: "web: no findings at CRITICAL or above; not scanned: web (Job web)"}
}

// A RayCluster's head Pod: trivy scans the Pods of a controller that isn't a built-in workload as Pods.
_rayPod: (_pod & {_name: "train-x7k2p-head-9wz4q", _kind: "RayCluster", _owner: "train-x7k2p", _uid: "6a4c0e1e-0000-4000-8000-000000000004", _image: "ml-team/ray:2.61.0-p1"}).out & {
	metadata: uid: "6a4c0e1e-0000-4000-8000-0000000000aa"
}

"a Pod run by a custom controller waits on the Pod's own report": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [_rayPod]
	expect: {phase: "running", message: "waiting for trivy to scan web: Pod train-x7k2p-head-9wz4q, container web"}
}

"a Pod run by a custom controller is judged on the Pod's own report": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out & {"vela/kube": "#List": [
		{$params: resource: kind: "Pod", $returns: values: items: [_rayPod]},
		{$params: resource: kind: "VulnerabilityReport", $returns: values: items: [
			(_vulns & {_name: "pod-train-x7k2p-head-9wz4q-web", _kind: "Pod", _owner: "train-x7k2p-head-9wz4q", _uid: "6a4c0e1e-0000-4000-8000-0000000000aa", _critical: 2}).out,
		]},
		{$params: resource: kind: "ExposedSecretReport", $returns: values: items: []},
	]}
	expect: {phase: "failed", message: "web: 2 CRITICAL in ml-team/ray:2.61.0-p1 (CVE-2026-1000, CVE-2026-1001)"}
}

// _scanJob is trivy's scan Job for the web ReplicaSet, in the operator's namespace.
_scanJob: {
	_kind:       *"ReplicaSet" | string
	_owner:      *"web-7d9f" | string
	_conditions: *[] | [...{...}]
	out: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: {
			name:      "scan-vulnerabilityreport-7b5d9c6f8"
			namespace: "trivy-system"
			labels: {
				"app.kubernetes.io/managed-by":      "trivy-operator"
				"vulnerabilityReport.scanner":       "Trivy"
				"trivy-operator.resource.kind":      _kind
				"trivy-operator.resource.name":      _owner
				"trivy-operator.resource.namespace": "shop"
			}
		}
		spec: {activeDeadlineSeconds: 300, backoffLimit: 0}
		status: {
			if len(_conditions) == 0 {active: 1}
			conditions: _conditions
		}
	}
}

// _jobEvent is the Job controller's event on a scan Job that failed.
_jobEvent: {
	_reason: string
	_job:    *"scan-vulnerabilityreport-7b5d9c6f8" | string
	_count:  *1 | int
	_message: *[if _reason == "DeadlineExceeded" {"Job was active longer than specified deadline"}, "Job has reached the specified backoff limit"][0] | string
	out: {
		apiVersion: "v1"
		kind:       "Event"
		metadata: {name: "\(_job).18a3f2", namespace: "trivy-system"}
		involvedObject: {apiVersion: "batch/v1", kind: "Job", name: _job, namespace: "trivy-system"}
		reason:  _reason
		message: _message
		type:    [if _reason == "SuccessfulCreate" {"Normal"}, "Warning"][0]
		count:   _count
	}
}

// _scanning answers the step's reads of trivy's scan Jobs and the events on them.
_scanning: {
	_jobs: [...{...}]
	_events: [...{...}]
	out: "vela/kube": "#List": [
		{$params: resource: kind: "Job", $returns: values: items: _jobs},
		{$params: resource: kind: "Event", $returns: values: items: _events},
	]
}

"fails, naming the scan Job, when trivy's scan timed out": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out & (_scanning & {_jobs: [(_scanJob & {_conditions: [{type: "Failed", status: "True", reason: "DeadlineExceeded", message: "Job was active longer than specified deadline"}]}).out]}).out
	resources: [_webPod]
	expect: {phase: "failed", message: "trivy's scan of web: ReplicaSet web-7d9f timed out after 5m (Job scan-vulnerabilityreport-7b5d9c6f8 in trivy-system): raise the addon's scanJobTimeout, or scan a large image with its scanMode filesystem"}
}

"fails when an earlier scan Job of the same workload timed out, while trivy runs it again": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out & (_scanning & {_jobs: [(_scanJob).out], _events: [(_jobEvent & {_reason: "DeadlineExceeded", _count: 2}).out]}).out
	resources: [_webPod]
	expect: {phase: "failed", message: "trivy's scan of web: ReplicaSet web-7d9f timed out after 5m (Job scan-vulnerabilityreport-7b5d9c6f8 in trivy-system): raise the addon's scanJobTimeout, or scan a large image with its scanMode filesystem"}
}

"waits, naming the failure, when a scan Job failed for another reason": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out & (_scanning & {_jobs: [(_scanJob).out], _events: [(_jobEvent & {_reason: "BackoffLimitExceeded", _count: 2}).out]}).out
	resources: [_webPod]
	expect: {phase: "running", message: "waiting for trivy to scan web: ReplicaSet web-7d9f, container web; scan Job scan-vulnerabilityreport-7b5d9c6f8 in trivy-system failed 2 times (Job has reached the specified backoff limit): trivy-operator's logs name the reason"}
}

"waits as before while the scan Job runs": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out & (_scanning & {_jobs: [(_scanJob).out]}).out
	resources: [_webPod]
	expect: {phase: "running", message: "waiting for trivy to scan web: ReplicaSet web-7d9f, container web"}
}

"a scan Job that finished, kept by the chart's scanJobTTL, isn't a failure": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out & (_scanning & {_jobs: [(_scanJob & {_conditions: [{type: "Complete", status: "True", reason: "CompletionsReached"}]}).out]}).out
	resources: [_webPod]
	expect: {phase: "running", message: "waiting for trivy to scan web: ReplicaSet web-7d9f, container web"}
}

"events on other scan Jobs, and the scan Job's other events, are left out": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out & (_scanning & {_jobs: [(_scanJob).out], _events: [
		(_jobEvent & {_reason: "DeadlineExceeded", _job: "scan-vulnerabilityreport-5c4f8b7d6"}).out,
		(_jobEvent & {_reason: "SuccessfulCreate", _message: "Created pod: scan-vulnerabilityreport-7b5d9c6f8-x2x9q"}).out,
	]}).out
	resources: [_webPod]
	expect: {phase: "running", message: "waiting for trivy to scan web: ReplicaSet web-7d9f, container web"}
}

"another workload's failed scan Job is left out": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out & (_scanning & {_jobs: [(_scanJob & {_owner: "api-5f5f", _conditions: [{type: "Failed", status: "True", reason: "DeadlineExceeded"}]}).out], _events: [(_jobEvent & {_reason: "DeadlineExceeded"}).out]}).out
	resources: [_webPod]
	expect: {phase: "running", message: "waiting for trivy to scan web: ReplicaSet web-7d9f, container web"}
}

"scan Jobs aren't read once every report is in": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [_webPod, (_vulns & _webReport).out]
	expect: {
		phase:   "succeeded"
		message: "web: no findings at CRITICAL or above"
		calls: "vela/kube": "#List": [{$params: resource: kind: "Job"}] @contains() @not()
	}
}

"a report is matched by its owner, not its name, which trivy hashes past 63 characters": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [_webPod, (_vulns & _webReport & {_name: "replicaset-6b8f9c7d5", _critical: 1}).out]
	expect: {phase: "failed", message: "web: 1 CRITICAL in nginx:1.21 (CVE-2026-1000)"}
}

"another controller's report beside it is left out": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [
		_webPod, (_vulns & _webReport).out,
		(_vulns & {_name: "replicaset-web-5c6b-web", _owner: "web-5c6b", _uid: "6a4c0e1e-0000-4000-8000-000000000009", _critical: 4}).out,
	]
	expect: {phase: "succeeded", message: "web: no findings at CRITICAL or above"}
}

"a bare Pod is scanned as itself": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: _web}).out
	resources: [
		(_pod & {_name: "web", _kind: "", _owner: "", _uid: ""}).out,
	]
	expect: {phase: "running", message: "waiting for trivy to scan web: Pod web, container web"}
}

"every component is checked unless one is named": test.#WorkflowStepExec & _step & {
	mocks: (_app & {_services: [{name: "web", namespace: "shop"}, {name: "api", namespace: "shop"}]}).out
	resources: [
		_webPod,
		(_vulns & _webReport).out,
		(_pod & {_name: "api-5f5f-abcde", _component: "api", _owner: "api-5f5f", _uid: "6a4c0e1e-0000-4000-8000-000000000003", _image: "ghcr.io/example/api:1.0"}).out,
		(_vulns & {_name: "replicaset-api-5f5f-api", _container: "api", _owner: "api-5f5f", _uid: "6a4c0e1e-0000-4000-8000-000000000003", _critical: 1}).out,
	]
	expect: {phase: "failed", message: "api: 1 CRITICAL in ghcr.io/example/api:1.0 (CVE-2026-1000)"}
}

"component narrows the check to one": test.#WorkflowStepExec & _step & {
	parameter: component: "web"
	mocks: (_app & {_services: [{name: "web", namespace: "shop"}, {name: "api", namespace: "shop"}]}).out
	resources: [
		_webPod,
		(_vulns & _webReport).out,
	]
	expect: {phase: "succeeded", message: "web: no findings at CRITICAL or above"}
}

// eu's Pods and reports come from mocks: the test cluster is local.
_eu: {
	"vela/kube": "#List": [
		{$params: {cluster: "eu", resource: kind: "Pod"}, $returns: values: items: [_webPod]},
		{$params: {cluster: "eu", resource: kind: "VulnerabilityReport"}, $returns: values: items: [(_vulns & _webReport & {_critical: 3}).out]},
		{$params: {cluster: "eu", resource: kind: "ExposedSecretReport"}, $returns: values: items: []},
	]
}

"reads each cluster the component runs on, from the Application's status": test.#WorkflowStepExec & _step & {
	resources: [_webPod, (_vulns & _webReport).out]
	mocks: (_app & {_services: [{name: "web", namespace: "shop"}, {name: "web", namespace: "shop", cluster: "eu"}]}).out & _eu
	expect: {
		phase:   "failed"
		message: "web on eu: 3 CRITICAL in nginx:1.21 (CVE-2026-1000, CVE-2026-1001, CVE-2026-1002)"
	}
}

"clusters narrows the check to the clusters named": test.#WorkflowStepExec & _step & {
	parameter: clusters: ["local"]
	mocks: (_app & {_services: [{name: "web", namespace: "shop"}, {name: "web", namespace: "shop", cluster: "eu"}]}).out
	resources: [_webPod, (_vulns & _webReport).out]
	expect: {
		phase:   "succeeded"
		message: "web: no findings at CRITICAL or above"
		calls: "vela/kube": "#List": [{$params: cluster: "eu"}] @contains() @not()
	}
}
