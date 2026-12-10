import (
	"list"
	"strings"
)

"s3-role": {
	type:        "component"
	description: "An S3 role on a SeaweedFS store, assumed with a token from an OIDC provider: workloads trade the token for short-lived S3 credentials with the role's policies, so no S3 key is ever handed out."
	attributes: {
		workload: {
			definition: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "S3Role"}
			type: "s3roles.seaweed.seaweedfs.com"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status != _|_ if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" if c.status == "True" {c}]
				isHealth: len(_ready) > 0
				"""#
			customStatus: #"""
				_ready: [if context.output.status != _|_ if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				// Before the operator sets Ready, the conditions it did set say why.
				_why: [if len(_ready) == 0 if context.output.status != _|_ if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.message != _|_ if c.message != "" {c.message}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					for m in _why {m},
					"Waiting for the SeaweedFS operator",
				][0]
				"""#
			details: #"""
				if context.output.status != _|_ if context.output.status.roleName != _|_ {role: context.output.status.roleName}
				if context.output.status != _|_ if context.output.status.roleArn != _|_ {arn: context.output.status.roleArn}
				if context.output.status != _|_ if context.output.status.attachedPolicies != _|_ {policies: "\(len(context.output.status.attachedPolicies))"}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "S3Role"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			seaweedRef: {
				name: parameter.cluster.name
				if parameter.cluster.namespace != _|_ {namespace: parameter.cluster.namespace}
			}
			if parameter.name != _|_ {name: parameter.name}
			webIdentity: {
				providerRef: name: parameter.provider
				subjects: parameter.subjects
			}
			if parameter.policies != _|_ {policyRefs: [for p in parameter.policies {name: p}]}
			if parameter.description != _|_ {description: parameter.description}
			if parameter.maxSessionDuration != _|_ {maxSessionDuration: parameter.maxSessionDuration}
			reclaimPolicy: parameter.reclaimPolicy
		}
	}

	parameter: {
		// +usage=The store the role lives on: a cluster component's name, and its namespace when it isn't the Application's. A store in another namespace must be shared with this one (its shareWith)
		// +ui:label=Store
		cluster: {
			// +usage=The store's name
			// +ui:label=Name
			name: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The store's namespace. Default: the Application's
			// +ui:label=Namespace
			namespace?: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=The IAM role's name. Can't be changed once set. Default: the component's name
		// +ui:label=Role Name
		name?: string & =~"^[A-Za-z0-9_+=,.@-]{1,64}$"
		// +usage=The OIDC provider whose tokens may assume the role: an s3-oidc-provider in the Application's namespace, on the same store. The token's audience must be one of its client IDs
		// +ui:label=Provider
		provider: string & =~"."
		// +usage=The token subjects (the sub claim) allowed to assume the role, matched exactly, such as a SPIFFE ID. No wildcards, and no dollar sign followed by an opening brace, which the policy engine would expand
		// +ui:label=Subjects
		// +ui:placeholder=spiffe://example.org/ns/shop/sa/orders
		subjects: [...string & strings.MinRunes(1) & strings.MaxRunes(1024) & !~"\\$\\{"] & [_, ...] & list.MaxItems(100)
		// +usage=The policies the role's sessions get: s3-policy names, or the IAM policy names they set. At most 10
		// +ui:label=Policies
		policies?: [...string & =~"^.{1,128}$"] & list.MaxItems(10)
		// +usage=What the role is for
		// +ui:label=Description
		description?: string & =~"^.{0,1000}$"
		// +usage=The longest a session lasts, in seconds, from 3600 (an hour) to 43200 (12 hours). Default: the store's, an hour
		// +ui:advanced
		// +ui:label=Max Session
		maxSessionDuration?: int & >=3600 & <=43200
		// +usage=Whether removing the component deletes the role from the store (Delete) or leaves it there (Retain)
		// +ui:advanced
		// +ui:label=On Removal
		reclaimPolicy: *"Delete" | "Retain"
	}
}
