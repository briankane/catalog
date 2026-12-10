"s3-policy": {
	type:        "component"
	description: "An S3 policy on a SeaweedFS store: what its holders may do with which buckets, attached to the users or buckets named in subjects."
	attributes: {
		workload: {
			definition: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "S3Policy"}
			type: "s3policies.seaweed.seaweedfs.com"
		}
		status: {
			healthPolicy: #"""
				_objects: [context.output, if context.outputs != _|_ if context.outputs.binding != _|_ {context.outputs.binding}]
				_ready: [for o in _objects {[if o.status != _|_ if o.status.conditions != _|_ for c in o.status.conditions if c.type == "Ready" if c.status == "True" {c}]}]
				isHealth: len([for r in _ready if len(r) == 0 {r}]) == 0
				"""#
			customStatus: #"""
				_policy: [if context.output.status != _|_ if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				// Before the operator sets Ready, the conditions it did set say why.
				_why: [if len(_policy) == 0 if context.output.status != _|_ if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.message != _|_ if c.message != "" {c.message}]
				_binding: [if context.outputs != _|_ if context.outputs.binding != _|_ if context.outputs.binding.status != _|_ if context.outputs.binding.status.conditions != _|_ for c in context.outputs.binding.status.conditions if c.type == "Ready" {c}]
				_bound: len([if context.outputs != _|_ if context.outputs.binding != _|_ {true}]) > 0
				message: [
					for c in _policy if c.status != "True" if c.message != _|_ if c.message != "" {c.message},
					for c in _policy if c.status != "True" if c.reason != _|_ {c.reason},
					for c in _binding if c.status != "True" if c.message != _|_ if c.message != "" {"Binding: \(c.message)"},
					for c in _binding if c.status != "True" if c.reason != _|_ {"Binding: \(c.reason)"},
					if !_bound for c in _policy if c.status == "True" {"Ready"},
					for c in _policy if c.status == "True" for b in _binding if b.status == "True" {"Ready"},
					for m in _why {m},
					if len(_policy) > 0 {"Waiting for the binding"},
					"Waiting for the SeaweedFS operator",
				][0]
				"""#
			details: #"""
				if context.output.status != _|_ if context.output.status.policyName != _|_ {policy: context.output.status.policyName}
				if context.outputs != _|_ if context.outputs.binding != _|_ if context.outputs.binding.status != _|_ if context.outputs.binding.status.attachedSubjects != _|_ {attachedSubjects: "\(len(context.outputs.binding.status.attachedSubjects))"}
				if context.outputs != _|_ if context.outputs.binding != _|_ if context.outputs.binding.status != _|_ if context.outputs.binding.status.attachedBuckets != _|_ {attachedBuckets: "\(len(context.outputs.binding.status.attachedBuckets))"}
				"""#
		}
	}
}

template: {
	#Ref: {
		name: parameter.cluster.name
		if parameter.cluster.namespace != _|_ {namespace: parameter.cluster.namespace}
	}

	// The IAM policy name: subjects and roles refer to the policy by it.
	let Name = [if parameter.name != _|_ {parameter.name}, context.name][0]

	output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "S3Policy"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			seaweedRef: #Ref
			if parameter.name != _|_ {name: parameter.name}
			reclaimPolicy: parameter.reclaimPolicy
			if parameter.policy.statements != _|_ {
				statements: [for s in parameter.policy.statements {
					if s.sid != _|_ {sid: s.sid}
					effect:    s.effect
					actions:   s.actions
					resources: s.resources
				}]
			}
			if parameter.policy.document != _|_ {policyDocument: parameter.policy.document}
		}
	}

	if parameter.subjects != _|_ if len(parameter.subjects) > 0 {
		outputs: binding: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "S3PolicyBinding"
			metadata: {
				name:      context.name
				namespace: context.namespace
			}
			spec: {
				seaweedRef: #Ref
				policyRef: name: Name
				subjects: [for s in parameter.subjects {kind: s.kind, name: s.name}]
				reclaimPolicy: parameter.reclaimPolicy
			}
		}
	}

	parameter: {
		// +usage=The store the policy lives on: a cluster component's name, and its namespace when it isn't the Application's. A store in another namespace must be shared with this one (its shareWith)
		// +ui:label=Store
		cluster: {
			// +usage=The store's name
			// +ui:label=Name
			name: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The store's namespace. Default: the Application's
			// +ui:label=Namespace
			namespace?: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=The IAM policy's name, which users, buckets and roles attach it by. Names are global to the store, and the first to claim one keeps it. Can't be changed once set. Default: the component's name
		// +ui:label=Policy Name
		name?: string & =~"^.{1,128}$"
		// +usage=What the policy allows: structured statements, or a raw AWS-style JSON document for conditions, principals or NotResource
		// +ui:label=Policy
		// +ui:oneOf
		policy: close({
			// +usage=Statements, each allowing or denying actions on resources
			// +ui:label=Statements
			statements: [...{
				// +usage=The statement's id
				// +ui:label=ID
				sid?: string
				// +usage=Whether the statement allows or denies
				// +ui:label=Effect
				effect: *"Allow" | "Deny"
				// +usage=S3 actions, such as s3:GetObject; * means every S3 action
				// +ui:label=Actions
				// +ui:placeholder=s3:GetObject
				actions: [string & =~".", ...string & =~"."]
				// +usage=Buckets and objects, as a bucket name (my-bucket), a path in it (my-bucket/uploads/*) or a full ARN
				// +ui:label=Resources
				// +ui:placeholder=my-bucket/*
				resources: [string & =~".", ...string & =~"."]
			}] & [_, ...]
		}) | close({
			// +usage=A raw AWS-style policy document, as JSON. A bucket subject needs one, with a Principal in each statement
			// +ui:label=Document
			// +ui:type=TextArea
			document: string & =~"\\S"
		})
		// +usage=Who the policy applies to: S3 users (an s3-user's name) or buckets (as the bucket's policy, which needs a document with a Principal in each statement). The binding holds exactly this set, so removing one here detaches the policy from it
		// +ui:label=Attach To
		// +ui:rowKey=name
		// +ui:itemLabel=name
		subjects?: [...{
			// +usage=What the subject is
			// +ui:label=Kind
			// +ui:optionLabel=S3Identity:User
			kind: *"S3Identity" | "Bucket"
			// +usage=The user's or bucket's name in the store
			// +ui:label=Name
			name: string & =~"^.{1,256}$"
		}]
		// +usage=Whether removing the component deletes the policy from the store (Delete) or leaves it there (Retain)
		// +ui:advanced
		// +ui:label=On Removal
		reclaimPolicy: *"Delete" | "Retain"
	}
}
