import "vela/test"

_user: {
	definition: "seaweedfs/v1alpha1/s3-user"
	context: {name: "reports", namespace: "shop"}
}

"makes a user with a key, named for its namespace": test.#ComponentRender & _user & {
	parameter: cluster: name: "files"
	expect: {
		output: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "S3Identity"
			metadata: {name: "reports", namespace: "shop"}
			spec: {seaweedRef: {name: "files"} @exact(), name: "shop-reports", reclaimPolicy: "Delete"} @exact()
		}
		outputs: key: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "S3Credentials"
			metadata: {name: "reports", namespace: "shop"}
			spec: {
				seaweedRef: {name: "files"} @exact()
				identityRef: name: "shop-reports"
				secretRef: {name: "reports-s3", accessKeyField: "accessKey", secretKeyField: "secretKey"} @exact()
				reclaimPolicy: "Delete"
			} @exact()
		}
	}
}

"a store elsewhere, a name, a Secret, an account, disabled and kept": test.#ComponentRender & _user & {
	parameter: {
		cluster: {name: "files", namespace: "storage"}
		user: "reporting"
		key: secret: "reports-key"
		displayName: "Reports"
		email:       "reports@example.com"
		disabled:    true
		reclaimPolicy: "Retain"
	}
	expect: {
		output: spec: {
			seaweedRef: {name: "files", namespace: "storage"}
			name:          "reporting"
			disabled:      true
			account:       {displayName: "Reports", email: "reports@example.com"} @exact()
			reclaimPolicy: "Retain"
		}
		outputs: key: spec: {identityRef: name: "reporting", secretRef: name: "reports-key", reclaimPolicy: "Retain"}
	}
}

"key false makes the user alone": test.#ComponentRender & _user & {
	parameter: {cluster: name: "files", key: false}
	expect: {
		output: spec: {account?: _|_, disabled?: _|_}
		outputs: {} @exact()
	}
}

"refuses a user name IAM doesn't allow": test.#ComponentRender & _user & {
	parameter: {cluster: name: "files", user: "a b"}
	expect: error: =~"a b"
}

"healthy once the user and its key are Ready, naming the Secret": test.#ComponentStatus & _user & {
	parameter: cluster: name: "files"
	observed: {
		output: status: conditions: [{type: "Ready", status: "True"}]
		outputs: key: status: conditions: [{type: "Ready", status: "True"}]
	}
	expect: {healthy: true, message: "Ready", details: {user: "shop-reports", secret: "reports-s3"}}
}

"not ready while the name is taken on the store": test.#ComponentStatus & _user & {
	parameter: {cluster: name: "files", key: false}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Conflict", message: "identity name shop-reports is owned by another S3Identity"}]
	expect: {healthy: false, message: "identity name shop-reports is owned by another S3Identity", details: {user: "shop-reports"} @exact()}
}

"waits for the operator before it reports anything": test.#ComponentStatus & _user & {
	parameter: cluster: name: "files"
	observed: {output: status: {}, outputs: key: status: {}}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator"}
}

"on a store not shared with it, says so rather than Ready": test.#ComponentStatus & _user & {
	parameter: cluster: {name: "shared", namespace: "storage"}
	observed: {
		output: status: {phase: "Pending", conditions: [{type: "ReferenceGranted", status: "False", reason: "ReferenceGrantMissing", message: "cross-namespace seaweedRef to Seaweed \"shared\" in namespace \"storage\" is not permitted"}]}
		outputs: key: status: {phase: "Pending", conditions: [{type: "ReferenceGranted", status: "False", reason: "ReferenceGrantMissing", message: "cross-namespace seaweedRef to Seaweed \"shared\" in namespace \"storage\" is not permitted"}]}
	}
	expect: {healthy: false, message: "cross-namespace seaweedRef to Seaweed \"shared\" in namespace \"storage\" is not permitted"}
}
