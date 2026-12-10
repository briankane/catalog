bucket: {
	type:        "component"
	description: "An S3 bucket on a SeaweedFS store, with a key of the Application's own: the operator makes the key and writes it into a Secret beside the bucket."
	attributes: {
		workload: {
			definition: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "Bucket"}
			type: "buckets.seaweed.seaweedfs.com"
		}
		status: {
			healthPolicy: #"""
				_objects: [context.output, if context.outputs.identity != _|_ {context.outputs.identity}, if context.outputs.key != _|_ {context.outputs.key}]
				_ready: [for o in _objects {len([if o.status != _|_ if o.status.conditions != _|_ for c in o.status.conditions if c.type == "Ready" if c.status == "True" {c}])}]
				isHealth: len([for n in _ready if n == 0 {n}]) == 0
				"""#
			customStatus: #"""
				_named: [
					{what: "", o: context.output},
					if context.outputs.identity != _|_ {{what: "User: ", o: context.outputs.identity}},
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
				bucket:   context.output.spec.name
				endpoint: "http://\(context.output.spec.seaweedRef.name)-s3.\([if context.output.spec.seaweedRef.namespace != _|_ {context.output.spec.seaweedRef.namespace}, context.output.metadata.namespace][0]):8333"
				if context.outputs.key != _|_ {secret: context.outputs.key.spec.secretRef.name}
				if context.outputs.identity != _|_ {user: context.outputs.identity.spec.name}
				"""#
		}
	}
}

template: {
	_cluster: {
		name: parameter.cluster.name
		if parameter.cluster.namespace != _|_ {namespace: parameter.cluster.namespace}
	}
	_hasKey: (parameter.key & {...}) != _|_
	// IAM user names are global to the store, which other namespaces may share: the namespace keeps them apart.
	_user: [if _hasKey if parameter.key.user != _|_ {parameter.key.user}, "\(context.namespace)-\(context.name)"][0]
	_grants: [
		if _hasKey {{user: _user, actions: parameter.key.actions}},
		if parameter.access != _|_ for a in parameter.access {{user: a.user, actions: a.actions}},
	]
	_problems: [
		if parameter.type == "Vector" if _hasKey {"a Vector bucket takes no key: set key to false, and grant access with S3 Vectors policies"},
		if parameter.type == "Vector" if parameter.access != _|_ if len(parameter.access) > 0 {"a Vector bucket takes no access grants"},
		if parameter.type == "Vector" if parameter.versioning != _|_ {"a Vector bucket takes no versioning"},
		if parameter.type == "Vector" if parameter.objectLock {"a Vector bucket takes no object lock"},
		if parameter.type == "Vector" if parameter.quota != _|_ {"a Vector bucket takes no quota"},
		if parameter.type == "Vector" if parameter.anonymousRead {"a Vector bucket takes no anonymous reads"},
		if parameter.type == "Vector" if parameter.placement != _|_ {"a Vector bucket takes no placement"},
		if parameter.objectLock if parameter.versioning == _|_ {"objectLock needs versioning Enabled"},
		if parameter.objectLock if parameter.versioning != _|_ if parameter.versioning != "Enabled" {"objectLock needs versioning Enabled"},
		if parameter.defaultRetention != _|_ if !parameter.objectLock {"defaultRetention needs objectLock"},
		if parameter.defaultRetention != _|_ if parameter.defaultRetention.days != _|_ if parameter.defaultRetention.years != _|_ {"defaultRetention takes days or years, not both"},
		if parameter.defaultRetention != _|_ if parameter.defaultRetention.days == _|_ if parameter.defaultRetention.years == _|_ {"defaultRetention needs days or years"},
	]
	if len(_problems) > 0 {
		_refuse: "\(_problems[0])": true & false
	}

	output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "Bucket"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			name: [if parameter.name != _|_ {parameter.name}, context.name][0]
			type:          parameter.type
			seaweedRef:    _cluster
			reclaimPolicy: parameter.reclaimPolicy
			adoptExisting: parameter.adoptExisting
			if parameter.versioning != _|_ {versioning: parameter.versioning}
			if parameter.objectLock {objectLock: true}
			if parameter.defaultRetention != _|_ {
				defaultRetention: {
					mode: parameter.defaultRetention.mode
					if parameter.defaultRetention.days != _|_ {days: parameter.defaultRetention.days}
					if parameter.defaultRetention.years != _|_ {years: parameter.defaultRetention.years}
				}
			}
			if parameter.quota != _|_ {quota: {size: parameter.quota.size, enforce: parameter.quota.enforce}}
			if parameter.anonymousRead {anonymousRead: true}
			if parameter.placement != _|_ {placement: parameter.placement}
			if _hasKey {owner: _user}
			if len(_grants) > 0 {access: _grants}
		}
	}

	if _hasKey {
		outputs: {
			identity: {
				apiVersion: "seaweed.seaweedfs.com/v1"
				kind:       "S3Identity"
				metadata: {
					name:      context.name
					namespace: context.namespace
				}
				spec: {
					seaweedRef:    _cluster
					name:          _user
					reclaimPolicy: "Delete"
				}
			}
			// The operator makes the key pair and writes it into the Secret, which it owns.
			key: {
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
					reclaimPolicy: "Delete"
				}
			}
		}
	}

	parameter: {
		// +usage=The SeaweedFS store the bucket lives on, made with the cluster component. A store in another namespace must be shared with this one (its shareWith)
		// +ui:label=Store
		cluster: {
			// +usage=The store's name
			// +ui:label=Name
			name: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The store's namespace. Default: the Application's
			// +ui:label=Namespace
			namespace?: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=The S3 bucket name, unique on the store: 3 to 63 lowercase letters, digits, hyphens and dots. Can't change once made. Default: the component's name
		// +ui:label=Bucket Name
		// +ui:placeholder=uploads
		name?: string & =~"^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$" & !~"\\.\\." & !~"^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+$"
		// +usage=Object for an S3 bucket; Vector for an S3 Vectors bucket, which takes no key, access, versioning, lock, quota or placement. Can't change once made
		// +ui:label=Type
		type: *"Object" | "Vector"
		// +usage=The Application's own key to the bucket, which the operator makes and writes into a Secret in the Application's namespace, as accessKey and secretKey. Set false for none
		// +ui:label=Key
		key: *{
			// +usage=The Secret the operator writes the key into. Default: the component name with -s3 after it
			// +ui:label=Secret
			secret?: string & =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=The key's user on the store, which owns the bucket. Unique on the store. Default: the namespace and the component name, joined by a hyphen
			// +ui:advanced
			// +ui:label=User
			user?: string & =~"^[A-Za-z0-9+=,.@_-]{1,256}$"
			// +usage=What the key may do on the bucket
			// +ui:label=Actions
			actions: *["Read", "Write", "List", "Tagging"] | [...("Read" | "Write" | "List" | "Tagging" | "Admin")]
		} | false
		// +usage=Other users on the store, by name, and what each may do on the bucket. Each must exist already, such as one made with the s3-user component
		// +ui:label=Access
		// +ui:rowKey=user
		// +ui:itemLabel=user
		access?: [...{
			// +usage=The user's name on the store
			// +ui:label=User
			user: string & =~"^[A-Za-z0-9+=,.@_-]{1,256}$"
			// +usage=What the user may do
			// +ui:label=Actions
			actions: [...("Read" | "Write" | "List" | "Tagging" | "Admin")]
		}]
		// +usage=Keep each object's earlier versions: Enabled, or Suspended to stop keeping new ones. Once on, can't go back to off
		// +ui:label=Versioning
		versioning?: "Enabled" | "Suspended"
		// +usage=S3 Object Lock, which stops objects being changed or deleted for a time. Needs versioning Enabled; can't be turned off once on
		// +ui:advanced
		// +ui:label=Object Lock
		objectLock: *false | bool
		// +usage=How long each new object is locked, by default. Needs objectLock. Exactly one of days or years
		// +ui:advanced
		// +ui:label=Default Retention
		defaultRetention?: {
			// +usage=GOVERNANCE, which users with the bypass permission can shorten, or COMPLIANCE, which nobody can
			// +ui:label=Mode
			mode: "GOVERNANCE" | "COMPLIANCE"
			// +usage=Days to keep each object
			// +ui:label=Days
			days?: int & >=1
			// +usage=Years to keep each object
			// +ui:label=Years
			years?: int & >=1
		}
		// +usage=The most the bucket may hold
		// +ui:label=Quota
		quota?: {
			// +usage=Its size, such as 50Gi
			// +ui:label=Size
			// +ui:placeholder=50Gi
			size: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=Refuse writes past it; false only records it
			// +ui:label=Enforce
			enforce: *true | bool
		}
		// +usage=Let anyone read the bucket's objects, without a key
		// +ui:advanced
		// +ui:label=Anonymous Read
		anonymousRead: *false | bool
		// +usage=Where and how the bucket's data is stored
		// +ui:advanced
		// +ui:label=Placement
		placement?: {
			// +usage=Copies across data centers, racks and servers, as three digits, such as 001 for a second copy on another server
			// +ui:label=Replication
			// +ui:placeholder=001
			replication?: string & =~"^[0-9]{3}$"
			// +usage=How long objects live, such as 7d: a number then m, h, d, w, M or y
			// +ui:label=TTL
			// +ui:placeholder=7d
			ttl?: string & =~"^[1-9][0-9]*[mhdwMy]$"
			// +usage=The disk type to store on, such as ssd
			// +ui:label=Disk Type
			diskType?: string
			// +usage=The data center to store in
			// +ui:label=Data Center
			dataCenter?: string
			// +usage=The rack to store in
			// +ui:label=Rack
			rack?: string
		}
		// +usage=What deleting the component does to the bucket: Retain keeps it and its objects on the store, Delete removes them
		// +ui:label=Reclaim Policy
		reclaimPolicy: *"Retain" | "Delete"
		// +usage=Take over a bucket of this name already on the store, such as one an earlier component kept with Retain. It then belongs to this component, and Delete removes it
		// +ui:advanced
		// +ui:label=Adopt Existing
		adoptExisting: *false | bool
	}
}
