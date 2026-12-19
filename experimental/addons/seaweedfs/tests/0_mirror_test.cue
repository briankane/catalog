// Sorts first: vela def test's render cases leak the kinds they output into client-go's global scheme, and a step case
// applying one afterwards can fail in the apply's strategic merge.
import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/test"
)

_mirror: {
	definition: "seaweedfs/v1alpha1/mirror"
	crds: ["crds/buckets.yaml", "crds/s3credentials.yaml"]
	context: {appName: "move", namespace: "shop"}
}

// The step's Job is named for a hash of its namespace and session.
_jobName: "mirror-\(strings.SliceRunes(hex.Encode(sha256.Sum256("shop/test-step-id")), 0, 10))"

_minio: {
	endpoint: "https://minio.tenant.svc"
	credentials: secret: "minio-keys"
}
_ceph: {
	endpoint: "http://rook-ceph-rgw-store.rook-ceph.svc"
	credentials: {secret: "ceph-keys", accessKeyIdKey: "AWS_ACCESS_KEY_ID", secretAccessKeyKey: "AWS_SECRET_ACCESS_KEY"}
}
_toCeph: {source: _minio, destination: s3: _ceph}

// What the Job's pod says once it is done, for the mocked runs.
_said: {
	_msg:  string
	_type: *"Complete" | "Failed"
	_exit: *0 | int
	mocks: "vela/kube": {
		"#Apply": {$params: value: kind: "Job", $returns: value: status: conditions: [{type: _type, status: "True", message: "Job has reached the specified backoff limit"}]}
		"#List": {$params: resource: kind: "Pod", $returns: values: items: [{status: containerStatuses: [{state: terminated: {message: _msg, exitCode: _exit}}]}]}
	}
}

// --- the Job ---

"copies every bucket to a bucket of the same name, in a Job with no token that reads both keys from Secrets by name": test.#WorkflowStepExec & _mirror & {
	parameter: _toCeph
	expect: {
		phase:   "running"
		message: "Mirror to http://rook-ceph-rgw-store.rook-ceph.svc: running in Job \(_jobName)"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {name: _jobName, namespace: "shop", labels: "seaweedfs.oam.dev/step": "mirror"}
			spec: {
				backoffLimit:            2
				activeDeadlineSeconds:   21600
				ttlSecondsAfterFinished: 86400
				template: {
					metadata: labels: "seaweedfs.oam.dev/step": "mirror"
					spec: {
						restartPolicy:                "Never"
						automountServiceAccountToken: false
						enableServiceLinks:           false
						securityContext: {runAsNonRoot: true, runAsUser: 65534, runAsGroup: 65534, fsGroup: 65534, seccompProfile: type: "RuntimeDefault"} @exact()
						serviceAccountName?: _|_
						containers: [{
							name:  "rclone"
							image: "rclone/rclone:1.76.1@sha256:62dae32d3bf7a5d665b6bdb184ae8a154f94a4ef3481de0172d9f25768166134"
							command: ["/bin/sh", "-c", =~"rclone \\$CA --use-json-log"]
							args?: _|_
							env: [
								{name: "HOME", value: "/tmp"},
								{name: "RCLONE_CONFIG", value: "/tmp/rclone.conf"},
								{name: "MODE", value: "copy"},
								{name: "BUCKETS", value: "*"},
								{name: "VERIFY", value: "hash"},
								{name: "TRANSFERS", value: "4"},
								{name: "RCLONE_CONFIG_SRC_TYPE", value: "s3"},
								{name: "RCLONE_CONFIG_SRC_PROVIDER", value: "Other"},
								{name: "RCLONE_CONFIG_SRC_ENDPOINT", value: "https://minio.tenant.svc"},
								{name: "RCLONE_CONFIG_SRC_FORCE_PATH_STYLE", value: "true"},
								{name: "RCLONE_CONFIG_DST_TYPE", value: "s3"},
								{name: "RCLONE_CONFIG_DST_PROVIDER", value: "Other"},
								{name: "RCLONE_CONFIG_DST_ENDPOINT", value: "http://rook-ceph-rgw-store.rook-ceph.svc"},
								{name: "RCLONE_CONFIG_DST_FORCE_PATH_STYLE", value: "true"},
							] @exact()
							envFrom?:                 _|_
							terminationMessagePolicy: "File"
							resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}
							securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]} @exact()
							volumeMounts: [
								{name: "tmp", mountPath: "/tmp"},
								{name: "source", mountPath: "/secrets/source", readOnly: true},
								{name: "destination", mountPath: "/secrets/destination", readOnly: true},
							] @exact()
						}] @exact()
						volumes: [
							{name: "tmp", emptyDir: {}},
							{name: "source", secret: {secretName: "minio-keys", defaultMode: 288, items: [{key: "accessKey", path: "access-key-id"}, {key: "secretKey", path: "secret-access-key"}] @exact()}},
							{name: "destination", secret: {secretName: "ceph-keys", defaultMode: 288, items: [{key: "AWS_ACCESS_KEY_ID", path: "access-key-id"}, {key: "AWS_SECRET_ACCESS_KEY", path: "secret-access-key"}] @exact()}},
						] @exact()
					}
				}
			}
		}]
	}
}

"reads each key from its mounted Secret and masks both keys in what the Job says": test.#WorkflowStepExec & _mirror & {
	parameter: _toCeph
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _jobName, spec: template: spec: containers: [{command: [_, _, =~"SRC_ID=\\$\\(key source access-key-id\\)(.|\\n)*export RCLONE_CONFIG_SRC_ACCESS_KEY_ID=\"\\$SRC_ID\"(.|\\n)*fail\\(\\) \\{ say \"(.|\\n)*mask"]}]}]
}

"checks a copy one way and a sync both ways, fails on any difference, and masks the keys in its result": test.#WorkflowStepExec & _mirror & {
	parameter: _toCeph
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _jobName, spec: template: spec: containers: [{command: [_, _,
		=~"\\[ \"\\$MODE\" = copy \\] && way=\"--one-way\"" &
		=~"\\[ \"\\$VERIFY\" = content \\] && how=\"--download\"" &
		=~"\\[ \"\\$VERIFY\" != none \\]" &
		=~"\\$\\(printf '%s' \"\\$first\" \\| mask" &
		=~"fail\\(\\) \\{ say [^\\n]*\\| mask \\| tail" &
		=~"\\n\\[ \"\\$differences\" -eq 0 \\]$" &
		!~"set -x" & !~"--dump"]}]}]
}

"refuses a key written into the step, taking a Secret by name only": test.#WorkflowStepExec & _mirror & {
	parameter: {source: {endpoint: "https://minio.tenant.svc", credentials: {secret: "minio-keys", accessKey: "minioadmin"}}, destination: s3: _ceph}
	expect: {phase: "failed", message: =~"credentials.accessKey: field not allowed" & !~"minioadmin", calls: "vela/kube"?: "#Apply"?: _|_}
}

"refuses a secret access key written into the destination": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio, destination: s3: {endpoint: "http://ceph", credentials: {secret: "ceph-keys", secretAccessKey: "not-here"}}}
	expect: {phase: "failed", message: =~"parameter.destination" & !~"not-here", calls: "vela/kube"?: "#Apply"?: _|_}
}

"copies the buckets named, syncing when asked, and checks content in full": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos", "logs.2026"], region: "eu-west-1", pathStyle: false}, destination: s3: _ceph, mode: "sync", verify: "content", transfers: 16}
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _jobName, spec: template: spec: containers: [{env: [
		{name: "HOME"}, {name: "RCLONE_CONFIG"},
		{name: "MODE", value: "sync"},
		{name: "BUCKETS", value: "photos logs.2026"},
		{name: "VERIFY", value: "content"},
		{name: "TRANSFERS", value: "16"},
		{name: "RCLONE_CONFIG_SRC_TYPE"}, {name: "RCLONE_CONFIG_SRC_PROVIDER"}, {name: "RCLONE_CONFIG_SRC_ENDPOINT"},
		{name: "RCLONE_CONFIG_SRC_FORCE_PATH_STYLE", value: "false"},
		{name: "RCLONE_CONFIG_SRC_REGION", value: "eu-west-1"},
		{name: "RCLONE_CONFIG_DST_TYPE"}, {name: "RCLONE_CONFIG_DST_PROVIDER"}, {name: "RCLONE_CONFIG_DST_ENDPOINT"}, {name: "RCLONE_CONFIG_DST_FORCE_PATH_STYLE"},
	] @exact()}]}]
}

"copies one bucket into a destination bucket's folder, which it doesn't try to make": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: s3: _ceph & {bucket: "archive", prefix: "/minio/photos/"}}
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _jobName, spec: template: spec: containers: [{env: [
		{name: "TARGET", value: "archive/minio/photos"},
		{name: "RCLONE_CONFIG_DST_NO_CHECK_BUCKET", value: "true"},
	] @contains()}]}]
}

"trusts each store's own CA, from Secrets by name": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {ca: secret: "minio-ca"}, destination: s3: _ceph & {ca: {secret: "ceph-ca", key: "root.pem"}}}
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _jobName, spec: template: spec: {
		containers: [{volumeMounts: [
			{name: "tmp"}, {name: "source"}, {name: "destination"},
			{name: "source-ca", mountPath: "/secrets/source-ca", readOnly: true},
			{name: "destination-ca", mountPath: "/secrets/destination-ca", readOnly: true},
		] @exact()}]
		volumes: [
			{name: "tmp"}, {name: "source"},
			{name: "source-ca", secret: {secretName: "minio-ca", items: [{key: "ca.crt", path: "ca.crt"}] @exact()}},
			{name: "destination"},
			{name: "destination-ca", secret: {secretName: "ceph-ca", items: [{key: "root.pem", path: "ca.crt"}] @exact()}},
		] @exact()
	}}]
}

"runs for the timeout, with the retries and resources asked for": test.#WorkflowStepExec & _mirror & {
	parameter: _toCeph & {timeout: "30m", retries: 0, resources: {requests: {cpu: "1", memory: "1Gi"}, limits: memory: "2Gi"}}
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _jobName, spec: {
		backoffLimit:          0
		activeDeadlineSeconds: 1800
		template: spec: containers: [{resources: {requests: {cpu: "1", memory: "1Gi"}, limits: memory: "2Gi"} @exact()}]
	}}]
}

// --- refusals ---

"refuses a destination bucket for every source bucket": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio, destination: s3: _ceph & {bucket: "archive"}}
	expect: {phase: "failed", message: =~"^a destination bucket takes one source bucket", calls: "vela/kube"?: "#Apply"?: _|_}
}

"refuses a destination bucket for two source buckets": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["a1b", "c2d"]}, destination: s3: _ceph & {bucket: "archive"}}
	expect: {phase: "failed", message: =~"^a destination bucket takes one source bucket"}
}

"refuses a prefix without a destination bucket": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: s3: _ceph & {prefix: "old"}}
	expect: {phase: "failed", message: "destination.s3.prefix needs destination.s3.bucket"}
}

"refuses copying every bucket onto itself": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio, destination: s3: _minio}
	expect: {phase: "failed", message: "the source and the destination are the same buckets on https://minio.tenant.svc"}
}

"refuses copying a bucket onto itself by name": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: s3: _minio & {bucket: "photos"}}
	expect: {phase: "failed", message: "the source and the destination are the same buckets on https://minio.tenant.svc"}
}

"copies a bucket to another on the same store": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: s3: _minio & {bucket: "photos-copy"}}
	expect: {phase: "running", resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _jobName}]}
}

"copies a bucket onto itself under a prefix": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: s3: _minio & {bucket: "photos", prefix: "snapshot"}}
	expect: phase: "running"
}

"refuses an endpoint with no scheme": test.#WorkflowStepExec & _mirror & {
	parameter: {source: {endpoint: "minio.tenant.svc", credentials: secret: "minio-keys"}, destination: s3: _ceph}
	expect: {phase: "failed", message: =~"endpoint", calls: "vela/kube"?: "#Apply"?: _|_}
}

"refuses a bucket name S3 can't have": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["Photos"]}, destination: s3: _ceph}
	expect: {phase: "failed", message: =~"buckets"}
}

"refuses a mode it doesn't know": test.#WorkflowStepExec & _mirror & {
	parameter: _toCeph & {mode: "move"}
	expect: {phase: "failed", message: =~"parameter.mode"}
}

"refuses a destination that is both an S3 store and a bucket component": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: {s3: _ceph, seaweedfs: bucket: "photos"}}
	expect: {phase: "failed", calls: "vela/kube"?: "#Apply"?: _|_}
}

// --- results ---

"succeeds with what it carried and that the copy checked out": test.#WorkflowStepExec & _mirror & (_said & {_msg: #"{"buckets":3,"objects":1000,"bytes":52428800,"copied":1000,"deleted":0,"differences":0,"first":""}"#}) & {
	parameter: _toCeph
	expect: {phase: "succeeded", message: "Mirror to http://rook-ceph-rgw-store.rook-ceph.svc: 3 buckets, 1000 objects (52428800 bytes): 1000 copied, verified, no differences"}
}

"says what a sync deleted, and when nothing was checked": test.#WorkflowStepExec & _mirror & (_said & {_msg: #"{"buckets":1,"objects":10,"bytes":100,"copied":2,"deleted":3,"differences":0,"first":""}"#}) & {
	parameter: _toCeph & {mode: "sync", verify: "none"}
	expect: {phase: "succeeded", message: "Mirror to http://rook-ceph-rgw-store.rook-ceph.svc: 1 buckets, 10 objects (100 bytes): 2 copied, 3 deleted, not verified"}
}

"fails naming the first difference the check found": test.#WorkflowStepExec & _mirror & (_said & {_type: "Failed", _exit: 1, _msg: #"{"buckets":1,"objects":10,"bytes":100,"copied":10,"deleted":0,"differences":1,"first":"photos/cat.jpg"}"#}) & {
	parameter: _toCeph
	expect: {phase: "failed", message: "Mirror to http://rook-ceph-rgw-store.rook-ceph.svc failed: 1 buckets, 10 objects (100 bytes): 10 copied, 1 differences, the first photos/cat.jpg"}
}

"fails with why rclone stopped": test.#WorkflowStepExec & _mirror & (_said & {_type: "Failed", _exit: 1, _msg: #"{"error":"copy of bucket photos: AccessDenied: Access Denied"}"#}) & {
	parameter: _toCeph
	expect: {phase: "failed", message: "Mirror to http://rook-ceph-rgw-store.rook-ceph.svc failed: copy of bucket photos: AccessDenied: Access Denied"}
}

"fails with the Job's reason when the pod said nothing": test.#WorkflowStepExec & _mirror & (_said & {_type: "Failed", _exit: 137, _msg: ""}) & {
	parameter: _toCeph
	expect: {phase: "failed", message: "Mirror to http://rook-ceph-rgw-store.rook-ceph.svc failed: Job has reached the specified backoff limit"}
}

// --- a bucket component as the destination ---

_bucket: {
	apiVersion: "seaweed.seaweedfs.com/v1"
	kind:       "Bucket"
	metadata: {name: "photos", namespace: "shop"}
	spec: {name: "shop-photos", seaweedRef: name: "files"}
}
_key: {
	_ready: *"True" | string
	out: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "S3Credentials"
		metadata: {name: "photos", namespace: "shop"}
		spec: {seaweedRef: name: "files", secretRef: {name: "photos-key", accessKeyField: "accessKey", secretKeyField: "secretKey"}}
		status: conditions: [{type: "Ready", status: _ready, reason: "R", message: "", lastTransitionTime: "2026-12-19T10:00:00Z"}]
	}
}

"writes into a bucket component's bucket with the key the operator made for it": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: seaweedfs: {bucket: "photos", prefix: "from-minio"}}
	resources: [_bucket, (_key & {}).out]
	expect: {
		phase:   "running"
		message: "Mirror to http://files-s3.shop.svc:8333: running in Job \(_jobName)"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: name: _jobName
			spec: template: spec: {
				containers: [{env: [
					{name: "TARGET", value: "shop-photos/from-minio"},
					{name: "RCLONE_CONFIG_DST_ENDPOINT", value: "http://files-s3.shop.svc:8333"},
					{name: "RCLONE_CONFIG_DST_FORCE_PATH_STYLE", value: "true"},
					{name: "RCLONE_CONFIG_DST_NO_CHECK_BUCKET", value: "true"},
				] @contains()}]
				volumes: [_, _, {name: "destination", secret: {secretName: "photos-key", items: [{key: "accessKey", path: "access-key-id"}, {key: "secretKey", path: "secret-access-key"}] @exact()}}] @exact()
			}
		}]
	}
}

"reads a bucket component's store in another namespace": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: seaweedfs: bucket: "photos"}
	resources: [_bucket & {spec: seaweedRef: namespace: "storage"}, (_key & {}).out]
	expect: message: "Mirror to http://files-s3.storage.svc:8333: running in Job \(_jobName)"
}

"waits for a bucket component's key, starting nothing": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: seaweedfs: bucket: "photos"}
	resources: [_bucket, (_key & {_ready: "False"}).out]
	expect: {phase: "running", message: "Waiting for bucket shop/photos's key", calls: "vela/kube"?: "#Apply"?: _|_}
}

"fails on a bucket component with no key of its own": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: seaweedfs: bucket: "photos"}
	resources: [_bucket]
	expect: {phase: "failed", message: =~"^bucket shop/photos has no key of its own"}
}

"fails on a bucket component that doesn't exist": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio & {buckets: ["photos"]}, destination: seaweedfs: bucket: "nope"}
	expect: {phase: "failed", message: =~"^can't read bucket component shop/nope"}
}

"refuses every source bucket into a bucket component": test.#WorkflowStepExec & _mirror & {
	parameter: {source: _minio, destination: seaweedfs: bucket: "photos"}
	resources: [_bucket, (_key & {}).out]
	expect: {phase: "failed", message: "a bucket component takes one source bucket: name that one in source.buckets"}
}
