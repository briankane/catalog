"bucket-lifecycle": {
	type:        "trait"
	description: "Expires a bucket's objects, old versions and unfinished uploads by age, with S3 lifecycle rules."
	attributes: {
		appliesToWorkloads: ["buckets.seaweed.seaweedfs.com"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_ready: [if context.outputs.lifecycle.status != _|_ if context.outputs.lifecycle.status.conditions != _|_ for c in context.outputs.lifecycle.status.conditions if c.type == "Ready" if c.status == "True" {c}]
				isHealth: len(_ready) > 0
				"""#
			customStatus: #"""
				_ready: [if context.outputs.lifecycle.status != _|_ if context.outputs.lifecycle.status.conditions != _|_ for c in context.outputs.lifecycle.status.conditions if c.type == "Ready" {c}]
				// Before the operator sets Ready, the conditions it did set say why.
				_why: [if len(_ready) == 0 if context.outputs.lifecycle.status != _|_ if context.outputs.lifecycle.status.conditions != _|_ for c in context.outputs.lifecycle.status.conditions if c.message != _|_ if c.message != "" {c.message}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					for m in _why {m},
					"Waiting for the SeaweedFS operator",
				][0]
				"""#
			details: #"""
				rules: "\(len(context.outputs.lifecycle.spec.rules))"
				if context.outputs.lifecycle.status != _|_ if context.outputs.lifecycle.status.appliedRules != _|_ {appliedRules: "\(context.outputs.lifecycle.status.appliedRules)"}
				"""#
		}
	}
}

template: {
	outputs: lifecycle: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "BucketLifecyclePolicy"
		metadata: name: context.name
		spec: {
			// The component's Bucket, in the same namespace.
			bucketRef: name: context.name
			reclaimPolicy: parameter.reclaimPolicy
			rules: [for r in parameter.rules {
				id: r.id
				status: [if r.enabled {"Enabled"}, "Disabled"][0]
				if r.prefix != _|_ {prefix: r.prefix}
				if r.expireAfterDays != _|_ || r.expiredObjectDeleteMarker {
					expiration: {
						if r.expireAfterDays != _|_ {days: r.expireAfterDays}
						if r.expiredObjectDeleteMarker {expiredObjectDeleteMarker: true}
					}
				}
				if r.noncurrentVersions != _|_ {
					noncurrentVersionExpiration: {
						noncurrentDays: r.noncurrentVersions.afterDays
						if r.noncurrentVersions.keep != _|_ {newerNoncurrentVersions: r.noncurrentVersions.keep}
					}
				}
				if r.abortUploadsAfterDays != _|_ {abortIncompleteMultipartUpload: daysAfterInitiation: r.abortUploadsAfterDays}
			}]
		}
	}

	if len(parameter.rules) == 0 {
		_refuseNone: "rules needs at least one rule": true & false
	}
	_empty: [for r in parameter.rules if r.expireAfterDays == _|_ if !r.expiredObjectDeleteMarker if r.noncurrentVersions == _|_ if r.abortUploadsAfterDays == _|_ {r.id}]
	if len(_empty) > 0 {
		_refuse: "rule \(_empty[0]) sets nothing to expire: give it expireAfterDays, expiredObjectDeleteMarker, noncurrentVersions or abortUploadsAfterDays": true & false
	}

	parameter: {
		// +usage=The rules, which replace any the bucket had
		// +ui:label=Rules
		// +ui:rowKey=id
		// +ui:itemLabel=id
		rules: [...{
			// +usage=The rule's name, unique in the bucket
			// +ui:label=ID
			id: string & =~"^.{1,255}$"
			// +usage=Apply the rule; false keeps it but stops it
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Only objects whose keys start with this. Default: every object
			// +ui:label=Prefix
			// +ui:placeholder=logs/
			prefix?: string
			// +usage=Delete objects this many days after they were written
			// +ui:label=Expire After Days
			expireAfterDays?: int & >=1
			// +usage=Remove delete markers with no older versions behind them, in a versioned bucket
			// +ui:advanced
			// +ui:label=Expired Delete Markers
			expiredObjectDeleteMarker: *false | bool
			// +usage=Delete the older versions of objects, in a versioned bucket
			// +ui:advanced
			// +ui:label=Older Versions
			noncurrentVersions?: {
				// +usage=Days after a version was replaced
				// +ui:label=After Days
				afterDays: int & >=1
				// +usage=The newest older versions to keep anyway
				// +ui:label=Keep
				keep?: int & >=0
			}
			// +usage=Abandon multipart uploads not finished after this many days
			// +ui:label=Abort Uploads After Days
			abortUploadsAfterDays?: int & >=1
		}]
		// +usage=What removing the trait does to the bucket's rules: Delete clears them, Retain leaves them on the bucket
		// +ui:advanced
		// +ui:label=Reclaim Policy
		reclaimPolicy: *"Delete" | "Retain"
	}
}
