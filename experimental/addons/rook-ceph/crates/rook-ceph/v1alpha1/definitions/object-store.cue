"object-store": {
	type:        "component"
	alias:       "Ceph Object Store"
	description: "An S3 object store, served by Ceph's RADOS gateway on a ClusterIP Service in rook-ceph, with a StorageClass that bucket components claim buckets from. Rook keeps the store's pools when the component goes, and refuses to delete it while it holds a bucket or a user."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ceph.rook.io/v1"
				kind:       "CephObjectStore"
			}
			type: "cephobjectstores.ceph.rook.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.phase | "") == "Ready"
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$bc: *parameter.bucketClass | {}
				$class: *$bc.name | context.name
				$on: *$bc.enabled | true
				$g: *parameter.gateway | {}
				$endpoint: "http://rook-ceph-rgw-\(context.name).rook-ceph.svc:\(*$g.port | 80)"
				$conds: *$s.conditions | []
				$blocked: [for c in $conds if c.type == "DeletionIsBlocked" if c.status == "True" if c.message != _|_ {c.message}]
				$deleting: (*$o.metadata.deletionTimestamp | "") != "" || (*$s.phase | "") == "Deleting"
				message: [
					if len($blocked) > 0 {"Deletion blocked: \($blocked[0])"},
					if $deleting {"Deleting"},
					if (*$s.phase | "") == "Failure" {"Failed: \(*$s.message | "see kubectl -n rook-ceph describe cephobjectstore \(context.name)")"},
					if (*$s.phase | "") != "Ready" {"\(*$s.phase | "Pending"): waiting for Rook to start the gateway"},
					if $on {"Ready: S3 at \($endpoint), buckets from StorageClass \($class)"},
					"Ready: S3 at \($endpoint)",
				][0]
				"""#
			details: #"""
				$bc: *parameter.bucketClass | {}
				$g: *parameter.gateway | {}
				endpoint: "http://rook-ceph-rgw-\(context.name).rook-ceph.svc:\(*$g.port | 80)"
				bucketClass: [if (*$bc.enabled | true) {*$bc.name | context.name}, ""][0]
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=Copies Ceph keeps of the store's metadata (its buckets' indexes). Default: 3. 1 only with allowSingleReplica
		// +ui:label=Metadata Replicas
		metadataReplicas: *3 | int & >=1 & <=7
		// +usage=Copies Ceph keeps of each object. Default: 3. 1 only with allowSingleReplica
		// +ui:label=Data Replicas
		dataReplicas: *3 | int & >=1 & <=7
		// +usage=Allow one copy, for a test cluster: lose the OSD and the store is gone
		// +ui:advanced
		// +ui:label=Allow a Single Replica
		allowSingleReplica: *false | bool
		// +usage=What each copy must be apart from the others: host, osd (for a cluster on one node), zone or rack. Default: host
		// +ui:label=Failure Domain
		// +ui:optionLabel=host:Host
		// +ui:optionLabel=osd:OSD
		// +ui:optionLabel=zone:Zone
		// +ui:optionLabel=rack:Rack
		failureDomain: *"host" | "osd" | "zone" | "rack"
		// +usage=The RADOS gateways serving S3
		// +ui:label=Gateway
		gateway: {
			// +usage=Gateway pods, behind one Service. Default: 1
			// +ui:label=Instances
			instances: *1 | int & >=1
			// +usage=Port of the Service, over plain HTTP inside the cluster. Default: 80
			// +ui:label=Port
			port: *80 | int & >=1 & <=65535
		}
		// +usage=The StorageClass bucket components claim buckets from
		// +ui:label=Bucket Class
		bucketClass: {
			// +usage=Make the StorageClass
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=Its name. Default: the component's name
			// +ui:label=Name
			// +ui:placeholder=ceph-bucket
			name?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=What happens to a bucket when its claim goes: Delete removes it and every object in it, Retain keeps it. Default: Delete
			// +ui:label=Reclaim Policy
			reclaimPolicy: *"Delete" | "Retain"
		}
	}

	let NS = "rook-ceph"
	let Class = [if parameter.bucketClass.name != _|_ {parameter.bucketClass.name}, context.name][0]
	let Pool = {
		failureDomain: parameter.failureDomain
		#size:         int
		replicated: {size: #size, requireSafeReplicaSize: #size > 1}
	}

	output: {
		apiVersion: "ceph.rook.io/v1"
		kind:       "CephObjectStore"
		metadata: {name: context.name, namespace: NS}
		spec: {
			metadataPool: Pool & {#size: parameter.metadataReplicas}
			dataPool: Pool & {#size: parameter.dataReplicas}
			// Deleting the component leaves the store's pools and every object in them.
			preservePoolsOnDelete: true
			gateway: {
				port:      parameter.gateway.port
				instances: parameter.gateway.instances
			}
		}
	}
	outputs: {
		if parameter.bucketClass.enabled {
			"bucket-class": {
				apiVersion: "storage.k8s.io/v1"
				kind:       "StorageClass"
				metadata: name: Class
				provisioner:   "rook-ceph.ceph.rook.io/bucket"
				reclaimPolicy: parameter.bucketClass.reclaimPolicy
				parameters: {
					objectStoreName:      context.name
					objectStoreNamespace: NS
				}
			}
		}
	}

	errs: [
		if parameter.metadataReplicas == 1 || parameter.dataReplicas == 1 if !parameter.allowSingleReplica {"replicas 1 keeps one copy, lost with its OSD: set allowSingleReplica for a test cluster, or use 2 or more"},
	]
}
