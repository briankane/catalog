"s3-user": {
	type:        "component"
	description: "A user on a SeaweedFS store, for access to several buckets, with a key the operator makes and writes into a Secret in the Application's namespace."
	attributes: {
		workload: {
			definition: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "S3Identity"}
			type: "s3identities.seaweed.seaweedfs.com"
		}
		status: {
			healthPolicy: #"""
				_objects: [context.output, if context.outputs.key != _|_ {context.outputs.key}]
				_ready: [for o in _objects {len([if o.status != _|_ if o.status.conditions != _|_ for c in o.status.conditions if c.type == "Ready" if c.status == "True" {c}])}]
				isHealth: len([for n in _ready if n == 0 {n}]) == 0
				"""#
			customStatus: #"""
				_named: [
					{what: "", o: context.output},
					if context.outputs.key != _|_ {{what: "Key: ", o: context.outputs.key}},
				]
				_notReady: [for n in _named if n.o.status != _|_ if n.o.status.conditions != _|_ for c in n.o.status.conditions if c.type == "Ready" if c.status != "True" {
					[if c.message != _|_ if c.message != "" {n.what + c.message}, if c.reason != _|_ {n.what + c.reason}, n.what + "not ready"][0]
				}]
				// Before the operator sets Ready on an object, the conditions it did set say why.
				_blocked: [for n in _named if n.o.status != _|_ if n.o.status.conditions != _|_ if len([for c in n.o.status.conditions if c.type == "Ready" {c}]) == 0 for c in n.o.status.conditions if c.message != _|_ if c.message != "" {n.what + c.message}]
				_readyCount: len([for n in _named if n.o.status != _|_ if n.o.status.conditions != _|_ for c in n.o.status.conditions if c.type == "Ready" if c.status == "True" {c}])
				message: [
					for m in _notReady {m},
					for m in _blocked {m},
					if _readyCount == len(_named) {"Ready"},
					"Waiting for the SeaweedFS operator",
				][0]
				"""#
			details: #"""
				user: context.output.spec.name
				if context.outputs.key != _|_ {secret: context.outputs.key.spec.secretRef.name}
				"""#
		}
	}
}

template: {
	_cluster: {
		name: parameter.cluster.name
		if parameter.cluster.namespace != _|_ {namespace: parameter.cluster.namespace}
	}
	// IAM user names are global to the store, which other namespaces may share: the namespace keeps them apart.
	_user: [if parameter.user != _|_ {parameter.user}, "\(context.namespace)-\(context.name)"][0]
	_hasKey: (parameter.key & {...}) != _|_

	output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "S3Identity"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			seaweedRef:    _cluster
			name:          _user
			reclaimPolicy: parameter.reclaimPolicy
			if parameter.disabled {disabled: true}
			if parameter.displayName != _|_ || parameter.email != _|_ {
				account: {
					if parameter.displayName != _|_ {displayName: parameter.displayName}
					if parameter.email != _|_ {email: parameter.email}
				}
			}
		}
	}

	if _hasKey {
		// The operator makes the key pair and writes it into the Secret, which it owns.
		outputs: key: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "S3Credentials"
			metadata: {
				name:      context.name
				namespace: context.namespace
			}
			spec: {
				seaweedRef: _cluster
				identityRef: name: _user
				secretRef: {
					name: [if parameter.key.secret != _|_ {parameter.key.secret}, "\(context.name)-s3"][0]
					accessKeyField: "accessKey"
					secretKeyField: "secretKey"
				}
				reclaimPolicy: parameter.reclaimPolicy
			}
		}
	}

	parameter: {
		// +usage=The SeaweedFS store the user is on, made with the cluster component. A store in another namespace must be shared with this one (its shareWith)
		// +ui:label=Store
		cluster: {
			// +usage=The store's name
			// +ui:label=Name
			name: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The store's namespace. Default: the Application's
			// +ui:label=Namespace
			namespace?: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=The user's name on the store, as buckets' access and policies name it. Unique on the store; can't change once made. Default: the namespace and the component name, joined by a hyphen
		// +ui:label=User
		user?: string & =~"^[A-Za-z0-9+=,.@_-]{1,256}$"
		// +usage=A key for the user, which the operator makes and writes into a Secret in the Application's namespace, as accessKey and secretKey. Set false for none
		// +ui:label=Key
		key: *{
			// +usage=The Secret the operator writes the key into. Default: the component name with -s3 after it
			// +ui:label=Secret
			secret?: string & =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		} | false
		// +usage=A name to show for the user
		// +ui:advanced
		// +ui:label=Display Name
		displayName?: string
		// +usage=An email address recorded on the user
		// +ui:advanced
		// +ui:label=Email
		email?: string & =~"^[^@\\s]+@[^@\\s]+$"
		// +usage=Keep the user and its keys, but refuse them
		// +ui:label=Disabled
		disabled: *false | bool
		// +usage=What deleting the component does to the user and its key on the store: Delete removes them, Retain keeps them
		// +ui:advanced
		// +ui:label=Reclaim Policy
		reclaimPolicy: *"Delete" | "Retain"
	}
}
