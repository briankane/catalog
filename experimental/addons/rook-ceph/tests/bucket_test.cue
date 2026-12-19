import "vela/test"

_b: {
	definition: "rook-ceph/v1alpha1/bucket"
	context: {name: "invoices", appName: "orders", namespace: "shop", appNamespace: "shop"}
	parameter: bucketClass: "ceph-bucket"
}

"claims a bucket with a generated name in the Application's namespace": test.#ComponentRender & _b & {
	expect: output: {
		apiVersion: "objectbucket.io/v1alpha1"
		kind:       "ObjectBucketClaim"
		metadata: {name: "invoices", namespace: "shop"}
		spec: {storageClassName: "ceph-bucket", generateBucketName: "invoices"} @exact()
	}
}

"claims a bucket by name, with limits as Rook reads them": test.#ComponentRender & _b & {
	parameter: {name: "shop-invoices", maxObjects: 10000, maxSize: "10G"}
	expect: output: {
		spec: {
			storageClassName: "ceph-bucket"
			bucketName:       "shop-invoices"
			additionalConfig: {maxObjects: "10000", maxSize: "10G"} @exact()
		} @exact()
	}
}

"refuses a bucket name S3 can't take": test.#ComponentRender & _b & {
	parameter: name: "Shop_Invoices"
	expect: error:   _
}

"bound, naming the Secret and ConfigMap the app reads": test.#ComponentStatus & _b & {
	observed: output: {spec: bucketName: "invoices-6b1c", status: phase: "Bound"}
	expect: {
		healthy: true
		message: "Bound: bucket invoices-6b1c, keys in Secret invoices, endpoint in ConfigMap invoices"
		details: {bucketName: "invoices-6b1c", secret: "invoices", configMap: "invoices"} @exact()
	}
}

"pending until Rook makes it": test.#ComponentStatus & _b & {
	observed: output: {}
	expect: {healthy: false, message: "Pending: waiting for Rook to make the bucket in StorageClass ceph-bucket"}
}
