import "vela/test"

"makes a store with one of each part, the S3 gateway serving S3 and the filer's metadata on a volume": test.#ComponentRender & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "shop"}
	expect: {
		output: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "Seaweed"
			metadata: {name: "files", namespace: "shop"}
			spec: {
				image:   "chrislusf/seaweedfs"
				version: "4.57"
				master: {replicas: 1, requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "256Mi"}
				volume: {replicas: 1, requests: {cpu: "250m", memory: "512Mi", storage: "10Gi"}, limits: memory: "512Mi", storageClassName?: _|_}
				filer: {
					replicas: 1
					s3: enabled: false
					persistence: {enabled: true, resources: requests: storage: "1Gi"}
				}
				s3: replicas: 1
				backup?: _|_
			}
		}
		outputs: {} @exact()
	}
}

"sizes each part as asked": test.#ComponentRender & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "shop"}
	parameter: {
		version: "4.56"
		master: replicas: 3
		volume: {replicas: 4, storage: "100Gi", class: "fast", memory: "2Gi"}
		filer: {replicas: 2, storage: "5Gi", class: "fast"}
		s3: {replicas: 2, cpu: "1"}
	}
	expect: output: spec: {
		version: "4.56"
		master: replicas: 3
		volume: {replicas: 4, storageClassName: "fast", requests: {storage: "100Gi", memory: "2Gi"}, limits: memory: "2Gi"}
		filer: {replicas: 2, persistence: {storageClassName: "fast", resources: requests: storage: "5Gi"}}
		s3: {replicas: 2, requests: cpu: "1"}
	}
}

"refuses an even number of masters, which can't hold a quorum": test.#ComponentRender & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "shop"}
	parameter: master: replicas: 2
	expect: error: =~"master.replicas"
}

"shareWith lets those namespaces' buckets, keys, policies and roles use the store": test.#ComponentRender & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "storage"}
	parameter: shareWith: ["team-a"]
	expect: outputs: grant: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "ResourceReferenceGrant"
		metadata: {name: "files-shared", namespace: "storage"}
		spec: {
			from: [
				{group: "seaweed.seaweedfs.com", kind: "Bucket", namespace:           "team-a"},
				{group: "seaweed.seaweedfs.com", kind: "S3Identity", namespace:       "team-a"},
				{group: "seaweed.seaweedfs.com", kind: "S3Credentials", namespace:    "team-a"},
				{group: "seaweed.seaweedfs.com", kind: "S3Policy", namespace:         "team-a"},
				{group: "seaweed.seaweedfs.com", kind: "S3PolicyBinding", namespace:  "team-a"},
				{group: "seaweed.seaweedfs.com", kind: "S3Role", namespace:           "team-a"},
				{group: "seaweed.seaweedfs.com", kind: "S3OIDCProvider", namespace:   "team-a"},
				{group: "seaweed.seaweedfs.com", kind: "SeaweedCSIDriver", namespace: "team-a"},
			] @exact()
			to: [{group: "seaweed.seaweedfs.com", kind: "Seaweed", name: "files"}] @exact()
		}
	}
}

"backup names its storages and schedules, a Secret only by name": test.#ComponentRender & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "shop"}
	parameter: backup: {
		storages: {
			offsite: {type: "s3", s3: {bucket: "snapshots", endpoint: "http://backup-s3.storage:8333", forcePathStyle: true}, credentialsSecret: "offsite-keys"}
			local: {type: "filesystem", filesystem: existingClaim: "files-backups"}
		}
		schedules: [{name: "nightly", schedule: "0 2 * * *", storage: "offsite", keep: 7}]
	}
	expect: output: spec: backup: {
		storages: {
			offsite: {type: "s3", s3: {bucket: "snapshots", endpoint: "http://backup-s3.storage:8333", forcePathStyle: true} @exact(), credentialsSecret: "offsite-keys", filesystem?: _|_}
			local: {type: "filesystem", filesystem: existingClaim: "files-backups", s3?: _|_}
		}
		schedule: [{name: "nightly", schedule: "0 2 * * *", storageName: "offsite", filerPath: "/", keep: 7}] @exact()
	}
}

"refuses a storage type it doesn't know": test.#ComponentRender & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "shop"}
	parameter: backup: storages: x: type: "ftp"
	expect: error: =~"ftp"
}

"healthy once the operator says Ready, naming the S3 endpoint": test.#ComponentStatus & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "shop"}
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Ready"}]
		s3: endpoint: "files-s3.shop:8333"
		filer: endpoint: "files-filer.shop:8888"
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {s3: "files-s3.shop:8333", filer: "files-filer.shop:8888", version: "4.57"}
	}
}

"says what it waits for": test.#ComponentStatus & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "shop"}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Progressing", message: "volume servers 0/1 ready"}]
	expect: {healthy: false, message: "volume servers 0/1 ready"}
}

"waits for the operator before it reports anything": test.#ComponentStatus & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "shop"}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator"}
}

"before Ready, says what the operator reports": test.#ComponentStatus & {
	definition: "seaweedfs/v1alpha1/cluster"
	context: {name: "files", namespace: "shop"}
	observed: output: status: conditions: [{type: "Progressing", status: "True", reason: "Rolling", message: "masters 0/1 ready"}]
	expect: {healthy: false, message: "masters 0/1 ready"}
}
