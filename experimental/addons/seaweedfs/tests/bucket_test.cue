import "vela/test"

_bucket: {
	definition: "seaweedfs/v1alpha1/bucket"
	context: {name: "uploads", namespace: "shop"}
}

"makes a bucket on a store in its namespace, with a key of its own that owns it": test.#ComponentRender & _bucket & {
	parameter: cluster: name: "files"
	expect: {
		output: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "Bucket"
			metadata: {name: "uploads", namespace: "shop"}
			spec: {
				name:          "uploads"
				type:          "Object"
				seaweedRef:    {name: "files"} @exact()
				reclaimPolicy: "Retain"
				adoptExisting: false
				owner:         "shop-uploads"
				access: [{user: "shop-uploads", actions: ["Read", "Write", "List", "Tagging"]}] @exact()
				clusterRef?:       _|_
				versioning?:       _|_
				objectLock?:       _|_
				quota?:            _|_
				defaultRetention?: _|_
				anonymousRead?:    _|_
				placement?:        _|_
			}
		}
		outputs: {
			identity: {
				apiVersion: "seaweed.seaweedfs.com/v1"
				kind:       "S3Identity"
				metadata: {name: "uploads", namespace: "shop"}
				spec: {seaweedRef: {name: "files"} @exact(), name: "shop-uploads", reclaimPolicy: "Delete"} @exact()
			}
			key: {
				apiVersion: "seaweed.seaweedfs.com/v1"
				kind:       "S3Credentials"
				metadata: {name: "uploads", namespace: "shop"}
				// The Secret by name only: the operator makes the key pair and writes it there.
				spec: {
					seaweedRef: {name: "files"} @exact()
					identityRef: name: "shop-uploads"
					secretRef: {name: "uploads-s3", accessKeyField: "accessKey", secretKeyField: "secretKey"} @exact()
					reclaimPolicy: "Delete"
				} @exact()
			}
		} @exact()
	}
}

"a store in another namespace, a bucket name, a Secret and a user of its own": test.#ComponentRender & _bucket & {
	parameter: {
		cluster: {name: "files", namespace: "storage"}
		name: "shop-uploads.v2"
		key: {secret: "uploads-key", user: "shop-app", actions: ["Read", "List"]}
	}
	expect: {
		output: spec: {
			name: "shop-uploads.v2"
			seaweedRef: {name: "files", namespace: "storage"}
			owner: "shop-app"
			access: [{user: "shop-app", actions: ["Read", "List"]}] @exact()
		}
		outputs: {
			identity: spec: {seaweedRef: {name: "files", namespace: "storage"}, name: "shop-app"}
			key: spec: {seaweedRef: namespace: "storage", identityRef: name: "shop-app", secretRef: {name: "uploads-key", namespace?: _|_}}
		}
	}
}

"key false makes the bucket alone, granting only the users named": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", key: false, access: [{user: "reports", actions: ["Read"]}]}
	expect: {
		output: spec: {owner?: _|_, access: [{user: "reports", actions: ["Read"]}] @exact()}
		outputs: {} @exact()
	}
}

"key false and no access leaves the bucket to the store's admin": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", key: false}
	expect: {
		output: spec: {owner?: _|_, access?: _|_}
		outputs: {} @exact()
	}
}

"versioning, object lock with retention, a quota, anonymous reads and placement pass through": test.#ComponentRender & _bucket & {
	parameter: {
		cluster: name: "files"
		versioning: "Enabled"
		objectLock: true
		defaultRetention: {mode: "GOVERNANCE", days: 30}
		quota: {size: "50Gi", enforce: false}
		anonymousRead: true
		placement: {replication: "001", ttl: "7d"}
		reclaimPolicy: "Delete"
		adoptExisting: true
	}
	expect: output: spec: {
		versioning: "Enabled"
		objectLock: true
		defaultRetention: {mode: "GOVERNANCE", days: 30} @exact()
		quota: {size: "50Gi", enforce: false}
		anonymousRead: true
		placement: {replication: "001", ttl: "7d"} @exact()
		reclaimPolicy: "Delete"
		adoptExisting: true
	}
}

"a Vector bucket with key false": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", type: "Vector", key: false}
	expect: {
		output: spec: {type: "Vector", owner?: _|_, access?: _|_}
		outputs: {} @exact()
	}
}

"refuses a Vector bucket with a key": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", type: "Vector"}
	expect: error: =~"a Vector bucket takes no key"
}

"refuses a Vector bucket with a quota": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", type: "Vector", key: false, quota: size: "1Gi"}
	expect: error: =~"a Vector bucket takes no quota"
}

"refuses object lock without versioning": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", objectLock: true}
	expect: error: =~"objectLock needs versioning Enabled"
}

"refuses object lock with versioning suspended": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", objectLock: true, versioning: "Suspended"}
	expect: error: =~"objectLock needs versioning Enabled"
}

"refuses retention without object lock": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", versioning: "Enabled", defaultRetention: {mode: "COMPLIANCE", years: 1}}
	expect: error: =~"defaultRetention needs objectLock"
}

"refuses retention with both days and years": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", versioning: "Enabled", objectLock: true, defaultRetention: {mode: "COMPLIANCE", days: 1, years: 1}}
	expect: error: =~"defaultRetention takes days or years, not both"
}

"refuses retention with neither days nor years": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", versioning: "Enabled", objectLock: true, defaultRetention: mode: "COMPLIANCE"}
	expect: error: =~"defaultRetention needs days or years"
}

"refuses a bucket name S3 doesn't allow": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", name: "Uploads"}
	expect: error: =~"Uploads"
}

"refuses a bucket name with two dots in a row": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", name: "a..b"}
	expect: error: =~"a\\.\\.b"
}

"refuses a bucket name shaped like an IP address": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", name: "10.0.0.1"}
	expect: error: =~"10\\.0\\.0\\.1"
}

"refuses an action S3 doesn't have": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", access: [{user: "reports", actions: ["Delete"]}]}
	expect: error: =~"Delete"
}

"refuses Off for versioning, which a bucket can't return to": test.#ComponentRender & _bucket & {
	parameter: {cluster: name: "files", versioning: "Off"}
	expect: error: =~"Off"
}

"healthy once the bucket, its user and its key are Ready, naming the Secret and the endpoint": test.#ComponentStatus & _bucket & {
	parameter: cluster: {name: "files", namespace: "storage"}
	observed: {
		output: status: conditions: [{type: "Ready", status: "True"}]
		outputs: {
			identity: status: conditions: [{type: "Ready", status: "True"}]
			key: status: conditions: [{type: "Ready", status: "True"}]
		}
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {bucket: "uploads", endpoint: "http://files-s3.storage:8333", secret: "uploads-s3", user: "shop-uploads"}
	}
}

"the endpoint is in the Application's namespace when the store is": test.#ComponentStatus & _bucket & {
	parameter: {cluster: name: "files", key: false}
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: {healthy: true, message: "Ready", details: {bucket: "uploads", endpoint: "http://files-s3.shop:8333"} @exact()}
}

"not ready while the key isn't, which says why": test.#ComponentStatus & _bucket & {
	parameter: cluster: name: "files"
	observed: {
		output: status: conditions: [{type: "Ready", status: "True"}]
		outputs: {
			identity: status: conditions: [{type: "Ready", status: "True"}]
			key: status: conditions: [{type: "Ready", status: "False", reason: "Pending", message: "identity not found"}]
		}
	}
	expect: {healthy: false, message: "Key: identity not found"}
}

"not ready while the store refuses the namespace": test.#ComponentStatus & _bucket & {
	parameter: {cluster: {name: "files", namespace: "storage"}, key: false}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "ClusterRefForbidden"}]
	expect: {healthy: false, message: "ClusterRefForbidden"}
}

"waits for the operator before it reports anything": test.#ComponentStatus & _bucket & {
	parameter: cluster: name: "files"
	observed: {
		output: status: {}
		outputs: {identity: status: {}, key: status: {}}
	}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator"}
}

"on a store not shared with it, says so rather than Ready": test.#ComponentStatus & _bucket & {
	parameter: cluster: {name: "shared", namespace: "storage"}
	observed: {
		output: status: {phase: "Pending", conditions: [{type: "ClusterRefForbidden", status: "True", reason: "ReferenceGrantMissing", message: "cross-namespace clusterRef to Seaweed \"shared\" in namespace \"storage\" is not permitted"}]}
		outputs: {
			identity: status: {phase: "Pending", conditions: [{type: "ReferenceGranted", status: "False", reason: "ReferenceGrantMissing", message: "cross-namespace seaweedRef to Seaweed \"shared\" in namespace \"storage\" is not permitted"}]}
			key: status: {phase: "Pending", conditions: [{type: "ReferenceGranted", status: "False", reason: "ReferenceGrantMissing", message: "cross-namespace seaweedRef to Seaweed \"shared\" in namespace \"storage\" is not permitted"}]}
		}
	}
	expect: {healthy: false, message: "cross-namespace clusterRef to Seaweed \"shared\" in namespace \"storage\" is not permitted"}
}
