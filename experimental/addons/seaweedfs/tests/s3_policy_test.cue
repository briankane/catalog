import "vela/test"

_policy: {
	definition: "seaweedfs/v1alpha1/s3-policy"
	context: {name: "uploads-rw", namespace: "shop"}
}

"makes the policy from statements, with no binding when nothing is attached": test.#ComponentRender & _policy & {
	parameter: {
		cluster: name: "files"
		policy: statements: [
			{actions: ["s3:ListBucket"], resources: ["uploads"]},
			{sid: "rw", effect: "Allow", actions: ["s3:GetObject", "s3:PutObject"], resources: ["uploads/*"]},
		]
	}
	expect: {
		output: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "S3Policy"
			metadata: {name: "uploads-rw", namespace: "shop"}
			spec: {
				seaweedRef: {name: "files"} @exact()
				reclaimPolicy: "Delete"
				statements: [
					{effect: "Allow", actions: ["s3:ListBucket"], resources: ["uploads"], sid?: _|_},
					{sid: "rw", effect: "Allow", actions: ["s3:GetObject", "s3:PutObject"], resources: ["uploads/*"]},
				] @exact()
				policyDocument?: _|_
				name?:           _|_
			}
		}
		outputs: {} @exact()
	}
}

"takes a raw document in place of statements": test.#ComponentRender & _policy & {
	parameter: {
		cluster: name: "files"
		policy: document: #"{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":"*","Action":"s3:GetObject","Resource":"arn:aws:s3:::uploads/*"}]}"#
	}
	expect: output: spec: {
		policyDocument: =~"^\\{\"Version\""
		statements?:    _|_
	}
}

"refuses statements and a document together": test.#ComponentRender & _policy & {
	parameter: {
		cluster: name: "files"
		policy: {statements: [{actions: ["*"], resources: ["uploads"]}], document: "{}"}
	}
	expect: error: =~"policy"
}

"refuses an empty statement list": test.#ComponentRender & _policy & {
	parameter: {
		cluster: name: "files"
		policy: statements: []
	}
	expect: error: =~"statements"
}

"refuses an effect other than Allow or Deny": test.#ComponentRender & _policy & {
	parameter: {
		cluster: name: "files"
		policy: statements: [{effect: "Maybe", actions: ["*"], resources: ["uploads"]}]
	}
	expect: error: =~"Maybe"
}

"subjects attach the policy by its IAM name, on a store in another namespace": test.#ComponentRender & _policy & {
	parameter: {
		cluster: {name: "files", namespace: "storage"}
		name: "shop-uploads-rw"
		policy: statements: [{actions: ["*"], resources: ["uploads/*"]}]
		subjects: [{name: "orders"}, {kind: "Bucket", name: "uploads"}]
		reclaimPolicy: "Retain"
	}
	expect: {
		output: spec: {seaweedRef: {name: "files", namespace: "storage"}, name: "shop-uploads-rw", reclaimPolicy: "Retain"}
		outputs: binding: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "S3PolicyBinding"
			metadata: {name: "uploads-rw", namespace: "shop"}
			spec: {
				seaweedRef: {name: "files", namespace: "storage"}
				policyRef: name: "shop-uploads-rw"
				subjects: [{kind: "S3Identity", name: "orders"}, {kind: "Bucket", name: "uploads"}] @exact()
				reclaimPolicy: "Retain"
			}
		}
	}
}

"the binding names the component when the policy has no name of its own": test.#ComponentRender & _policy & {
	parameter: {
		cluster: name: "files"
		policy: statements: [{actions: ["*"], resources: ["uploads/*"]}]
		subjects: [{name: "orders"}]
	}
	expect: outputs: binding: spec: policyRef: name: "uploads-rw"
}

"refuses a subject kind the operator doesn't know": test.#ComponentRender & _policy & {
	parameter: {
		cluster: name: "files"
		policy: statements: [{actions: ["*"], resources: ["uploads/*"]}]
		subjects: [{kind: "Group", name: "devs"}]
	}
	expect: error: =~"Group"
}

"healthy once the policy is Ready, with no binding": test.#ComponentStatus & _policy & {
	parameter: {cluster: name: "files", policy: statements: [{actions: ["*"], resources: ["uploads/*"]}]}
	observed: output: status: {policyName: "uploads-rw", conditions: [{type: "Ready", status: "True", reason: "Reconciled"}]}
	expect: {healthy: true, message: "Ready", details: {policy: "uploads-rw"}}
}

"healthy once the policy and its binding are both Ready": test.#ComponentStatus & _policy & {
	parameter: {cluster: name: "files", policy: statements: [{actions: ["*"], resources: ["uploads/*"]}], subjects: [{name: "orders"}]}
	observed: {
		output: status: {policyName: "uploads-rw", conditions: [{type: "Ready", status: "True"}]}
		outputs: binding: status: {attachedSubjects: ["orders"], conditions: [{type: "Ready", status: "True"}]}
	}
	expect: {healthy: true, message: "Ready", details: {policy: "uploads-rw", attachedSubjects: "1"}}
}

"not healthy while the binding isn't, which says why": test.#ComponentStatus & _policy & {
	parameter: {cluster: name: "files", policy: statements: [{actions: ["*"], resources: ["uploads/*"]}], subjects: [{name: "orders"}]}
	observed: {
		output: status: conditions: [{type: "Ready", status: "True"}]
		outputs: binding: status: conditions: [{type: "Ready", status: "False", reason: "SubjectMissing", message: "identity orders not found"}]
	}
	expect: {healthy: false, message: "Binding: identity orders not found"}
}

"says why the policy isn't Ready": test.#ComponentStatus & _policy & {
	parameter: {cluster: name: "files", policy: statements: [{actions: ["*"], resources: ["uploads/*"]}]}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Conflict", message: "policy name uploads-rw is owned by shop/other"}]
	expect: {healthy: false, message: "policy name uploads-rw is owned by shop/other"}
}

"waits for the operator before it reports anything": test.#ComponentStatus & _policy & {
	parameter: {cluster: name: "files", policy: statements: [{actions: ["*"], resources: ["uploads/*"]}]}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator"}
}
