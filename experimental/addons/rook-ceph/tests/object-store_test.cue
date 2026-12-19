import "vela/test"

_o: {
	definition: "rook-ceph/v1alpha1/object-store"
	context: {name: "objects", appName: "storage", namespace: "vela-system", appNamespace: "vela-system"}
}

"renders a store that keeps its pools when deleted, and a bucket StorageClass": test.#ComponentRender & _o & {
	expect: {
		output: {
			apiVersion: "ceph.rook.io/v1"
			kind:       "CephObjectStore"
			metadata: {name: "objects", namespace: "rook-ceph"}
			spec: {
				metadataPool: {failureDomain: "host", replicated: {size: 3, requireSafeReplicaSize: true}} @exact()
				dataPool: {failureDomain: "host", replicated: {size: 3, requireSafeReplicaSize: true}} @exact()
				preservePoolsOnDelete: true
				gateway: {port: 80, instances: 1} @exact()
			} @exact()
		}
		outputs: "bucket-class": {
			apiVersion: "storage.k8s.io/v1"
			kind:       "StorageClass"
			metadata: name: "objects"
			provisioner:   "rook-ceph.ceph.rook.io/bucket"
			reclaimPolicy: "Delete"
			parameters: {objectStoreName: "objects", objectStoreNamespace: "rook-ceph"} @exact()
		}
	}
}

"names the bucket class and its reclaim policy, and sizes the gateway": test.#ComponentRender & _o & {
	parameter: {bucketClass: {name: "ceph-bucket", reclaimPolicy: "Retain"}, gateway: {instances: 2, port: 8080}, dataReplicas: 2}
	expect: {
		output: spec: {gateway: {port: 8080, instances: 2}, dataPool: replicated: size: 2}
		outputs: "bucket-class": {metadata: name: "ceph-bucket", reclaimPolicy: "Retain"}
	}
}

"makes no bucket class when switched off": test.#ComponentRender & _o & {
	parameter: bucketClass: enabled:  false
	expect: outputs: "bucket-class"?: _|_
}

"refuses one replica without allowSingleReplica": test.#ComponentRender & _o & {
	parameter: metadataReplicas: 1
	expect: error:               =~"replicas 1 keeps one copy"
}

"ready, with its endpoint and bucket class": test.#ComponentStatus & _o & {
	parameter: bucketClass: name: "ceph-bucket"
	observed: output: status: phase: "Ready"
	expect: {
		healthy: true
		message: "Ready: S3 at http://rook-ceph-rgw-objects.rook-ceph.svc:80, buckets from StorageClass ceph-bucket"
		details: {endpoint: "http://rook-ceph-rgw-objects.rook-ceph.svc:80", bucketClass: "ceph-bucket"}
	}
}

"says what blocks its deletion": test.#ComponentStatus & _o & {
	observed: output: {
		metadata: deletionTimestamp: "2026-12-19T10:00:00Z"
		status: {phase: "Ready", conditions: [{type: "DeletionIsBlocked", status: "True", message: "CephObjectStore \"rook-ceph/objects\" will not be deleted until all dependents are removed: buckets in the object store (could be from ObjectBucketClaims or COSI Buckets): [invoices]"}]}
	}
	expect: message: =~"^Deletion blocked: CephObjectStore .* buckets in the object store"
}

"waiting for the gateway": test.#ComponentStatus & _o & {
	observed: output: status: phase: "Progressing"
	expect: {healthy: false, message: "Progressing: waiting for Rook to start the gateway"}
}
