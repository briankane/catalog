// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "rook-ceph/v1alpha1/" + strings.TrimPrefix(_c.type, "rook-ceph/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name, appNamespace: _page.metadata.namespace}
	parameter: _c.properties
}

_blockPoolPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ceph-block
	  namespace: vela-system
	spec:
	  components:
	    - name: ceph-block
	      type: rook-ceph/v1alpha1/block-pool
	      properties:
	        storageClass:
	          reclaimPolicy: Retain
	          fsType: xfs
	        snapshotClass:
	          velero: true
	"""#)

_bucketPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: shop
	spec:
	  components:
	    - name: invoices
	      type: rook-ceph/v1alpha1/bucket
	      properties:
	        bucketClass: ceph-bucket
	        maxSize: 10G
	"""#)

_clusterPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ceph
	  namespace: vela-system
	spec:
	  components:
	    - name: ceph
	      type: rook-ceph/v1alpha1/cluster
	      properties:
	        storage:
	          nodes:
	            - name: storage-1
	              devices:
	                - name: /dev/disk/by-id/nvme-eui.0025385b71b2d1a1
	            - name: storage-2
	              devices:
	                - name: /dev/disk/by-id/nvme-eui.0025385b71b2d1a2
	            - name: storage-3
	              devices:
	                - name: /dev/disk/by-id/nvme-eui.0025385b71b2d1a3
	                  deviceClass: ssd
	        resources:
	          osd:
	            requests:
	              cpu: "1"
	              memory: 4Gi
	            limits:
	              memory: 8Gi
	"""#)

_filesystemPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ceph-filesystem
	  namespace: vela-system
	spec:
	  components:
	    - name: ceph-filesystem
	      type: rook-ceph/v1alpha1/filesystem
	      properties:
	        activeMDS: 2
	        storageClass:
	          name: shared
	"""#)

_objectStorePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: objects
	  namespace: vela-system
	spec:
	  components:
	    - name: objects
	      type: rook-ceph/v1alpha1/object-store
	      properties:
	        gateway:
	          instances: 2
	        bucketClass:
	          name: ceph-bucket
	"""#)

_objectUserPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: loki-storage
	  namespace: vela-system
	spec:
	  components:
	    - name: loki
	      type: rook-ceph/v1alpha1/object-user
	      properties:
	        store: objects
	        quotas:
	          maxSize: 500G
	"""#)

"cluster page: three nodes, a device class on the third, OSD resources": test.#ComponentRender & _comp & {
	_page: _clusterPage
	expect: output: spec: {
		storage: {
			nodes: [
				{name: "storage-1", devices: [{name: "/dev/disk/by-id/nvme-eui.0025385b71b2d1a1"}] @exact()},
				{name: "storage-2"},
				{name: "storage-3", devices: [{name: "/dev/disk/by-id/nvme-eui.0025385b71b2d1a3", config: deviceClass: "ssd"}] @exact()},
			] @exact()
		}
		resources: osd: {requests: {cpu: "1", memory: "4Gi"}, limits: memory: "8Gi"}
		cleanupPolicy?: _|_
	}
}

"block-pool page: a Retain class on xfs, its snapshots labelled for velero": test.#ComponentRender & _comp & {
	_page: _blockPoolPage
	expect: outputs: {
		"storage-class": {metadata: name: "ceph-block", reclaimPolicy: "Retain", parameters: "csi.storage.k8s.io/fstype": "xfs"}
		"snapshot-class": metadata: labels: "velero.io/csi-volumesnapshot-class": "true"
	}
}

"filesystem page: two active metadata servers, a class named shared": test.#ComponentRender & _comp & {
	_page: _filesystemPage
	expect: {
		output: spec: metadataServer: {activeCount: 2, activeStandby: true}
		outputs: "storage-class": metadata: name: "shared"
	}
}

"object-store page: two gateways, buckets from ceph-bucket": test.#ComponentRender & _comp & {
	_page: _objectStorePage
	expect: {
		output: spec: gateway: instances:        2
		outputs: "bucket-class": metadata: name: "ceph-bucket"
	}
}

"bucket page: a claim in the shop namespace, at most 10G": test.#ComponentRender & _comp & {
	_page: _bucketPage
	expect: output: {
		metadata: namespace: "shop"
		spec: {storageClassName: "ceph-bucket", generateBucketName: "invoices", additionalConfig: {maxSize: "10G"} @exact()}
	}
}

"object-user page: loki on objects, up to 500G": test.#ComponentRender & _comp & {
	_page: _objectUserPage
	expect: output: spec: {store: "objects", quotas: {maxSize: "500G"} @exact()}
}
