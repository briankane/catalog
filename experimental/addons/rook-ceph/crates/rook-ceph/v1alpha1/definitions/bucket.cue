bucket: {
	type:        "component"
	alias:       "Ceph S3 Bucket"
	description: "An S3 bucket in a Ceph object store, claimed in the Application's namespace. Rook writes its keys into a Secret, and its endpoint and name into a ConfigMap, both named after the component, for the app to read: KubeVela never sees the keys."
	attributes: {
		workload: {
			definition: {
				apiVersion: "objectbucket.io/v1alpha1"
				kind:       "ObjectBucketClaim"
			}
			type: "objectbucketclaims.objectbucket.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.phase | "") == "Bound"
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$phase: *$o.status.phase | ""
				$name: *$o.spec.bucketName | ""
				message: [
					if (*$o.metadata.deletionTimestamp | "") != "" {"Deleting"},
					if $phase == "Bound" {"Bound: bucket \($name), keys in Secret \(context.name), endpoint in ConfigMap \(context.name)"},
					if $phase == "Failed" {"Failed: the claim couldn't be provisioned; see kubectl -n \(context.namespace) describe objectbucketclaim \(context.name)"},
					"\([if $phase != "" {$phase}, "Pending"][0]): waiting for Rook to make the bucket in StorageClass \(parameter.bucketClass)",
				][0]
				"""#
			details: #"""
				$o: *context.output | {}
				bucketName: *$o.spec.bucketName | ""
				secret: context.name
				configMap: context.name
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=The object store's bucket StorageClass to claim from, an object-store component's bucket class
		// +ui:label=Bucket Class
		// +ui:placeholder=ceph-bucket
		bucketClass: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=The bucket's name in the store, unique across it. Default: one made from the component's name, with a random suffix
		// +ui:label=Bucket Name
		// +ui:placeholder=shop-invoices
		name?: =~"^[a-z0-9][-a-z0-9.]{1,61}[a-z0-9]$"
		// +usage=Most objects the bucket may hold
		// +ui:advanced
		// +ui:label=Max Objects
		maxObjects?: int & >=1
		// +usage=Most data the bucket may hold, such as 10G
		// +ui:advanced
		// +ui:label=Max Size
		// +ui:placeholder=10G
		maxSize?: =~"^[0-9]+[KMGTPE]i?$"
	}

	output: {
		apiVersion: "objectbucket.io/v1alpha1"
		kind:       "ObjectBucketClaim"
		metadata: name: context.name
		spec: {
			storageClassName: parameter.bucketClass
			if parameter.name != _|_ {bucketName: parameter.name}
			if parameter.name == _|_ {generateBucketName: context.name}
			if parameter.maxObjects != _|_ || parameter.maxSize != _|_ {
				additionalConfig: {
					if parameter.maxObjects != _|_ {maxObjects: "\(parameter.maxObjects)"}
					if parameter.maxSize != _|_ {maxSize: parameter.maxSize}
				}
			}
		}
	}
}
