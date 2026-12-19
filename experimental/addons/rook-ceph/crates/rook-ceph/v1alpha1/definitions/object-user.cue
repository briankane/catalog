"object-user": {
	type:        "component"
	alias:       "Ceph S3 User"
	description: "An S3 user of a Ceph object store, for a tool that needs keys of its own rather than one bucket. Rook writes its keys and the store's endpoint into a Secret in rook-ceph named for the store and the user: KubeVela never sees them."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ceph.rook.io/v1"
				kind:       "CephObjectStoreUser"
			}
			type: "cephobjectstoreusers.ceph.rook.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.phase | "") == "Ready"
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$phase: *$o.status.phase | ""
				$secret: "rook-ceph-object-user-\(parameter.store)-\(context.name)"
				message: [
					if (*$o.metadata.deletionTimestamp | "") != "" {"Deleting"},
					if $phase == "Ready" {"Ready: keys in Secret rook-ceph/\($secret)"},
					"\([if $phase != "" {$phase}, "Pending"][0]): waiting for Rook to make the user in store \(parameter.store)",
				][0]
				"""#
			details: #"""
				secret: "rook-ceph-object-user-\(parameter.store)-\(context.name)"
				namespace: "rook-ceph"
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=The object store the user belongs to, an object-store component's name
		// +ui:label=Store
		// +ui:placeholder=objects
		store: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=A name shown for the user in Ceph. Default: the component's name
		// +ui:label=Display Name
		displayName?: string
		// +usage=Admin rights over the store's own APIs, beyond the user's buckets, each read, write or both. Default: none
		// +ui:advanced
		// +ui:label=Capabilities
		capabilities?: {
			// +usage=Over other users
			// +ui:label=Users
			user?: "read" | "write" | "read, write" | "*"
			// +usage=Over every bucket, not only the user's own
			// +ui:label=Buckets
			bucket?: "read" | "write" | "read, write" | "*"
			// +usage=Over the store's metadata
			// +ui:label=Metadata
			metadata?: "read" | "write" | "read, write" | "*"
			// +usage=Over its usage statistics
			// +ui:label=Usage
			usage?: "read" | "write" | "read, write" | "*"
		}
		// +usage=Limits on what the user may store
		// +ui:advanced
		// +ui:label=Quotas
		quotas?: {
			// +usage=Most buckets the user may make
			// +ui:label=Max Buckets
			maxBuckets?: int & >=0
			// +usage=Most data across its buckets, such as 10G
			// +ui:label=Max Size
			// +ui:placeholder=10G
			maxSize?: =~"^[0-9]+[KMGTPE]i?$"
			// +usage=Most objects across its buckets
			// +ui:label=Max Objects
			maxObjects?: int & >=0
		}
	}

	output: {
		apiVersion: "ceph.rook.io/v1"
		kind:       "CephObjectStoreUser"
		metadata: {name: context.name, namespace: "rook-ceph"}
		spec: {
			store: parameter.store
			displayName: [if parameter.displayName != _|_ {parameter.displayName}, context.name][0]
			if parameter.capabilities != _|_ {capabilities: parameter.capabilities}
			if parameter.quotas != _|_ {quotas: parameter.quotas}
		}
	}
}
