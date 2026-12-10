import "vela/test"

_role: {
	definition: "seaweedfs/v1alpha1/s3-role"
	context: {name: "orders-runtime", namespace: "shop"}
}

"makes a role assumed with the provider's tokens for the subjects given": test.#ComponentRender & _role & {
	parameter: {
		cluster: name: "files"
		provider: "spire"
		subjects: ["spiffe://example.org/ns/shop/sa/orders"]
	}
	expect: output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "S3Role"
		metadata: {name: "orders-runtime", namespace: "shop"}
		spec: {
			seaweedRef: {name: "files"} @exact()
			webIdentity: {
				providerRef: name: "spire"
				subjects: ["spiffe://example.org/ns/shop/sa/orders"] @exact()
			}
			reclaimPolicy:       "Delete"
			name?:               _|_
			policyRefs?:         _|_
			description?:        _|_
			maxSessionDuration?: _|_
		}
	}
}

"names its policies, description and session length": test.#ComponentRender & _role & {
	parameter: {
		cluster: {name: "files", namespace: "storage"}
		name:     "orders-runtime@shop"
		provider: "spire"
		subjects: ["spiffe://example.org/ns/shop/sa/orders"]
		policies: ["uploads-rw", "reports-ro"]
		description:        "The orders service's S3 access"
		maxSessionDuration: 7200
		reclaimPolicy:      "Retain"
	}
	expect: output: spec: {
		seaweedRef: {name: "files", namespace: "storage"}
		name: "orders-runtime@shop"
		policyRefs: [{name: "uploads-rw"}, {name: "reports-ro"}] @exact()
		description:        "The orders service's S3 access"
		maxSessionDuration: 7200
		reclaimPolicy:      "Retain"
	}
}

"refuses a session shorter than an hour": test.#ComponentRender & _role & {
	parameter: {cluster: name: "files", provider: "spire", subjects: ["a"], maxSessionDuration: 600}
	expect: error: =~"maxSessionDuration"
}

"refuses a session longer than 12 hours": test.#ComponentRender & _role & {
	parameter: {cluster: name: "files", provider: "spire", subjects: ["a"], maxSessionDuration: 43201}
	expect: error: =~"maxSessionDuration"
}

"refuses a role with no subjects": test.#ComponentRender & _role & {
	parameter: {cluster: name: "files", provider: "spire", subjects: []}
	expect: error: =~"subjects"
}

"refuses a subject the policy engine would expand": test.#ComponentRender & _role & {
	parameter: {cluster: name: "files", provider: "spire", subjects: ["spiffe://example.org/${aws:username}"]}
	expect: error: =~"subjects"
}

"refuses more than 10 policies": test.#ComponentRender & _role & {
	parameter: {cluster: name: "files", provider: "spire", subjects: ["a"], policies: ["p1", "p2", "p3", "p4", "p5", "p6", "p7", "p8", "p9", "p10", "p11"]}
	expect: error: =~"policies"
}

"refuses a role name IAM won't take": test.#ComponentRender & _role & {
	parameter: {cluster: name: "files", name: "orders runtime", provider: "spire", subjects: ["a"]}
	expect: error: =~"orders runtime"
}

"healthy once Ready, naming the role and its ARN": test.#ComponentStatus & _role & {
	parameter: {cluster: name: "files", provider: "spire", subjects: ["a"], policies: ["uploads-rw"]}
	observed: output: status: {
		roleName: "orders-runtime"
		roleArn:  "arn:aws:iam::seaweedfs:role/orders-runtime"
		attachedPolicies: ["uploads-rw"]
		conditions: [{type: "Ready", status: "True", reason: "Reconciled"}]
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {role: "orders-runtime", arn: "arn:aws:iam::seaweedfs:role/orders-runtime", policies: "1"}
	}
}

"says why it isn't Ready": test.#ComponentStatus & _role & {
	parameter: {cluster: name: "files", provider: "spire", subjects: ["a"]}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "ProviderNotFound", message: "S3OIDCProvider spire not found"}]
	expect: {healthy: false, message: "S3OIDCProvider spire not found"}
}

"waits for the operator before it reports anything": test.#ComponentStatus & _role & {
	parameter: {cluster: name: "files", provider: "spire", subjects: ["a"]}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator"}
}

"on a store not shared with it, says so": test.#ComponentStatus & _role & {
	parameter: {cluster: {name: "shared", namespace: "storage"}, provider: "spire", subjects: ["spiffe://example.org/ns/shop/sa/orders"]}
	observed: output: status: {phase: "Pending", conditions: [{type: "ReferenceGranted", status: "False", reason: "ReferenceGrantMissing", message: "cross-namespace seaweedRef to Seaweed \"shared\" in namespace \"storage\" is not permitted"}]}
	expect: {healthy: false, message: "cross-namespace seaweedRef to Seaweed \"shared\" in namespace \"storage\" is not permitted"}
}
