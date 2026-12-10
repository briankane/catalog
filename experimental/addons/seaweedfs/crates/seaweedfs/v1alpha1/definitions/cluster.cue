cluster: {
	type:        "component"
	description: "A SeaweedFS store of the Application's own: masters, volume servers, a filer and an S3 gateway. It can be shared with other namespaces, whose buckets and keys then live on it."
	attributes: {
		workload: {
			definition: {apiVersion: "seaweed.seaweedfs.com/v1", kind: "Seaweed"}
			type: "seaweeds.seaweed.seaweedfs.com"
		}
		status: {
			healthPolicy: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" if c.status == "True" {c}]
				isHealth: len(_ready) > 0
				"""#
			customStatus: #"""
				_ready: [if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.type == "Ready" {c}]
				// Before the operator sets Ready, the conditions it did set say why.
				_why: [if len(_ready) == 0 if context.output.status.conditions != _|_ for c in context.output.status.conditions if c.message != _|_ if c.message != "" {c.message}]
				message: [
					for c in _ready if c.status == "True" {"Ready"},
					for c in _ready if c.message != _|_ if c.message != "" {c.message},
					for c in _ready if c.reason != _|_ {c.reason},
					for m in _why {m},
					"Waiting for the SeaweedFS operator",
				][0]
				"""#
			details: #"""
				if context.output.status.s3 != _|_ if context.output.status.s3.endpoint != _|_ {s3: context.output.status.s3.endpoint}
				if context.output.status.filer != _|_ if context.output.status.filer.endpoint != _|_ {filer: context.output.status.filer.endpoint}
				version: context.output.spec.version
				"""#
		}
	}
}

template: {
	#Resources: {
		_p: {cpu: string | number, memory: string, ...}
		requests: {cpu: _p.cpu, memory: _p.memory}
		limits: memory: _p.memory
	}

	output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "Seaweed"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			image:   "chrislusf/seaweedfs"
			version: parameter.version
			master: {
				replicas: parameter.master.replicas
				#Resources & {_p: parameter.master}
			}
			volume: {
				replicas: parameter.volume.replicas
				requests: {cpu: parameter.volume.cpu, memory: parameter.volume.memory, storage: parameter.volume.storage}
				limits: memory: parameter.volume.memory
				if parameter.volume.class != _|_ {storageClassName: parameter.volume.class}
			}
			filer: {
				replicas: parameter.filer.replicas
				#Resources & {_p: parameter.filer}

				// The S3 gateway below serves S3, so the filer doesn't too.
				s3: enabled: false
				// The filer's metadata: which file is where. Lose it and the volumes' data can't be found.
				persistence: {
					enabled: true
					resources: requests: storage: parameter.filer.storage
					if parameter.filer.class != _|_ {storageClassName: parameter.filer.class}
				}
			}
			s3: {
				replicas: parameter.s3.replicas
				#Resources & {_p: parameter.s3}
			}
			if parameter.backup != _|_ {
				backup: {
					storages: {for n, s in parameter.backup.storages {(n): {
						type: s.type
						if s.type == "s3" {s3: s.s3}
						if s.type == "gcs" {gcs: s.gcs}
						if s.type == "azure" {azure: s.azure}
						if s.type == "b2" {b2: s.b2}
						if s.type == "filesystem" {filesystem: s.filesystem}
						if s.credentialsSecret != _|_ {credentialsSecret: s.credentialsSecret}
					}}}
					if parameter.backup.schedules != _|_ {
						schedule: [for s in parameter.backup.schedules {
							name:        s.name
							schedule:    s.schedule
							storageName: s.storage
							filerPath:   s.filerPath
							if s.keep != _|_ {keep: s.keep}
						}]
					}
				}
			}
		}
	}

	// Lets the namespaces in shareWith point their buckets, keys, policies and roles at this store.
	if parameter.shareWith != _|_ if len(parameter.shareWith) > 0 {
		outputs: grant: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "ResourceReferenceGrant"
			metadata: {
				name:      "\(context.name)-shared"
				namespace: context.namespace
			}
			spec: {
				from: [for ns in parameter.shareWith for k in ["Bucket", "S3Identity", "S3Credentials", "S3Policy", "S3PolicyBinding", "S3Role", "S3OIDCProvider", "SeaweedCSIDriver"] {
					group:     "seaweed.seaweedfs.com"
					kind:      k
					namespace: ns
				}]
				to: [{group: "seaweed.seaweedfs.com", kind: "Seaweed", name: context.name}]
			}
		}
	}

	parameter: {
		// +usage=SeaweedFS version, as the image tag of chrislusf/seaweedfs
		// +ui:label=Version
		// +ui:placeholder=4.57
		version: *"4.57" | string & =~"^[0-9A-Za-z][0-9A-Za-z._-]*$"
		// +usage=The masters, which track where every volume is: 1, or 3 or 5 for a quorum that survives losing one or two
		// +ui:label=Masters
		master: {
			// +usage=Master replicas
			// +ui:label=Replicas
			replicas: *1 | 3 | 5
			// +usage=CPU each master asks for
			// +ui:type=CPU
			// +ui:label=CPU
			cpu: *"100m" | string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory each master asks for, and its limit
			// +ui:type=Memory
			// +ui:label=Memory
			memory: *"256Mi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The volume servers, which hold the data
		// +ui:label=Volume Servers
		volume: {
			// +usage=Volume server replicas
			// +ui:label=Replicas
			replicas: *1 | int & >=1
			// +usage=Each volume server's data volume
			// +ui:label=Storage
			storage: *"10Gi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=Storage class for the data volumes. Default: the cluster's
			// +ui:label=Storage Class
			class?: string
			// +usage=CPU each volume server asks for
			// +ui:type=CPU
			// +ui:label=CPU
			cpu: *"250m" | string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory each volume server asks for, and its limit
			// +ui:type=Memory
			// +ui:label=Memory
			memory: *"512Mi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The filer, which keeps the file and bucket metadata on a volume of its own
		// +ui:label=Filer
		filer: {
			// +usage=Filer replicas
			// +ui:label=Replicas
			replicas: *1 | int & >=1
			// +usage=The metadata volume
			// +ui:label=Storage
			storage: *"1Gi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=Storage class for the metadata volume. Default: the cluster's
			// +ui:label=Storage Class
			class?: string
			// +usage=CPU each filer asks for
			// +ui:type=CPU
			// +ui:label=CPU
			cpu: *"100m" | string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory each filer asks for, and its limit
			// +ui:type=Memory
			// +ui:label=Memory
			memory: *"256Mi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The S3 gateway, on port 8333 of a Service named for the component, with -s3 after it
		// +ui:label=S3 Gateway
		s3: {
			// +usage=Gateway replicas
			// +ui:label=Replicas
			replicas: *1 | int & >=1
			// +usage=CPU each gateway asks for
			// +ui:type=CPU
			// +ui:label=CPU
			cpu: *"100m" | string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory each gateway asks for, and its limit
			// +ui:type=Memory
			// +ui:label=Memory
			memory: *"256Mi" | string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=Namespaces whose Applications may put their buckets, keys, policies and roles on this store
		// +ui:label=Share With
		// +ui:placeholder=team-a
		shareWith?: [...string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
		// +usage=Where snapshots of the filer's metadata go, for the backup and restore workflow steps, and on what schedule
		// +ui:advanced
		// +ui:label=Backups
		backup?: {
			// +usage=Named destinations, each one of s3, gcs, azure, b2 or filesystem
			// +ui:label=Storages
			storages: [string]: {
				// +usage=The kind of destination
				// +ui:label=Type
				type: "s3" | "gcs" | "azure" | "b2" | "filesystem"
				if type == "s3" {
					// +usage=An S3 bucket
					// +ui:label=S3
					s3: {
						// +usage=The bucket, which must exist
						// +ui:label=Bucket
						bucket: string & =~"."
						// +usage=Its region. Default: us-east-2
						// +ui:label=Region
						region?: string
						// +usage=An S3 endpoint other than AWS's, such as another SeaweedFS's gateway
						// +ui:label=Endpoint
						// +ui:placeholder=http://backup-s3.storage:8333
						endpoint?: string
						// +usage=A folder in the bucket
						// +ui:label=Directory
						directory?: string
						// +usage=Address the bucket in the path rather than the host name, as most S3 stores other than AWS need
						// +ui:label=Path Style
						forcePathStyle?: bool
					}
				}
				if type == "gcs" {
					// +usage=A Google Cloud Storage bucket
					// +ui:label=GCS
					gcs: {
						// +usage=The bucket, which must exist
						// +ui:label=Bucket
						bucket: string & =~"."
						// +usage=A folder in the bucket
						// +ui:label=Directory
						directory?: string
					}
				}
				if type == "azure" {
					// +usage=An Azure Blob Storage container
					// +ui:label=Azure
					azure: {
						// +usage=The storage account
						// +ui:label=Account
						accountName: string & =~"."
						// +usage=The container, which must exist
						// +ui:label=Container
						container: string & =~"."
						// +usage=A folder in the container
						// +ui:label=Directory
						directory?: string
					}
				}
				if type == "b2" {
					// +usage=A Backblaze B2 bucket
					// +ui:label=B2
					b2: {
						// +usage=The bucket, which must exist
						// +ui:label=Bucket
						bucket: string & =~"."
						// +usage=A folder in the bucket
						// +ui:label=Directory
						directory?: string
					}
				}
				if type == "filesystem" {
					// +usage=A volume claim in the store's namespace
					// +ui:label=Filesystem
					filesystem: {
						// +usage=The claim, which must exist
						// +ui:label=Claim
						existingClaim: string & =~"."
					}
				}

				// +usage=A Secret in the store's namespace holding the destination's credentials, under the keys SeaweedFS reads (AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY for s3). Optional for s3 and gcs with the pod's own credentials; needed for azure and b2
				// +ui:label=Credentials Secret
				credentialsSecret?: string
			}
			// +usage=Snapshots taken on a schedule
			// +ui:label=Schedules
			// +ui:rowKey=name
			// +ui:itemLabel=name
			schedules?: [...{
				// +usage=The schedule's name, which prefixes the snapshots it takes
				// +ui:label=Name
				name: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,50}$"
				// +usage=When, as a cron expression
				// +ui:type=Cron
				// +ui:label=Schedule
				// +ui:placeholder=0 2 * * *
				schedule: string & =~"."
				// +usage=The storage, from storages above
				// +ui:label=Storage
				storage: string & =~"."
				// +usage=The part of the filer to snapshot
				// +ui:label=Path
				filerPath: *"/" | string
				// +usage=How many finished snapshots to keep. Default: all
				// +ui:label=Keep
				keep?: int & >=0
			}]
		}
	}
}
