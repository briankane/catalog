import "vela/test"

_lifecycle: {
	definition: "seaweedfs/v1alpha1/bucket-lifecycle"
	context: {name: "uploads", namespace: "shop"}
	workload: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "Bucket", metadata: name: "uploads"}
}

"expires objects by age, for the component's bucket": test.#TraitRender & _lifecycle & {
	parameter: rules: [{id: "logs", prefix: "logs/", expireAfterDays: 30}]
	expect: outputs: lifecycle: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "BucketLifecyclePolicy"
		metadata: name: "uploads"
		spec: {
			bucketRef: name: "uploads"
			reclaimPolicy: "Delete"
			rules: [{id: "logs", status: "Enabled", prefix: "logs/", expiration: {days: 30}}] @exact()
		}
	}
}

"old versions, delete markers and unfinished uploads, a rule switched off, and kept rules": test.#TraitRender & _lifecycle & {
	parameter: {
		rules: [
			{id: "versions", noncurrentVersions: {afterDays: 7, keep: 2}, expiredObjectDeleteMarker: true},
			{id: "uploads", abortUploadsAfterDays: 1, enabled: false},
		]
		reclaimPolicy: "Retain"
	}
	expect: outputs: lifecycle: spec: {
		reclaimPolicy: "Retain"
		rules: [
			{id: "versions", status: "Enabled", expiration: {expiredObjectDeleteMarker: true, days?: _|_}, noncurrentVersionExpiration: {noncurrentDays: 7, newerNoncurrentVersions: 2}, prefix?: _|_},
			{id: "uploads", status: "Disabled", abortIncompleteMultipartUpload: daysAfterInitiation: 1, expiration?: _|_},
		] @exact()
	}
}

"refuses a rule that expires nothing": test.#TraitRender & _lifecycle & {
	parameter: rules: [{id: "noop", prefix: "x/"}]
	expect: error: =~"rule noop sets nothing to expire"
}

"refuses no rules": test.#TraitRender & _lifecycle & {
	parameter: rules: []
	expect: error: =~"rules"
}

"healthy once the operator applies the rules": test.#TraitStatus & _lifecycle & {
	parameter: rules: [{id: "logs", expireAfterDays: 30}]
	observed: outputs: lifecycle: status: {appliedRules: 1, conditions: [{type: "Ready", status: "True"}]}
	expect: {healthy: true, message: "Ready", details: {rules: "1", appliedRules: "1"}}
}

"not ready while the bucket isn't found, which says why": test.#TraitStatus & _lifecycle & {
	parameter: rules: [{id: "logs", expireAfterDays: 30}]
	observed: outputs: lifecycle: status: conditions: [{type: "Ready", status: "False", reason: "BucketNotFound", message: "bucket uploads not found"}]
	expect: {healthy: false, message: "bucket uploads not found"}
}

"waits for the operator before it reports anything": test.#TraitStatus & _lifecycle & {
	parameter: rules: [{id: "logs", expireAfterDays: 30}]
	observed: outputs: lifecycle: {}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator", details: {rules: "1"} @exact()}
}
