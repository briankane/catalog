import "list"

"volume": {
	type:        "trait"
	description: "Gives the component's pods Longhorn volumes: a claim per entry on a Longhorn StorageClass, mounted into the first container, optionally restored from a snapshot or another claim and run by recurring jobs. Its health waits for each claim to be bound."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "jobs.batch"]
		podDisruptive: true
		// Only the trait's own claims: whether the pods started shows in the component's health.
		status: {
			healthPolicy: #"""
				$pending: [for k, o in context.outputs if (*o.status.phase | "") != "Bound" {k}]
				isHealth: len($pending) == 0
				"""#
			customStatus: #"""
				$claims: [for k, o in context.outputs {o}]
				$pending: [for o in $claims if (*o.status.phase | "") != "Bound" {"\(o.metadata.name) (\(*o.status.phase | "Pending"))"}]
				message: [
					if len($pending) > 0 {"Waiting for \(len($pending)) of \(len($claims)) claims to be bound, first \($pending[0])"},
					"Bound: \(len($claims)) Longhorn claims",
				][0]
				"""#
			details: #"""
				$all: [for k, o in context.outputs {o}]
				claims: len($all)
				bound: len([for o in $all if (*o.status.phase | "") == "Bound" {o}])
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=The volumes, each a claim of its own
		// +ui:label=Volumes
		// +ui:rowKey=name
		volumes: list.MinItems(1) & [...{
			// +usage=The claim's name, unique in the namespace
			// +ui:label=Name
			// +ui:placeholder=data
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,59}$"
			// +usage=Where the first container sees it: a directory, or with volumeMode Block, a device path
			// +ui:label=Mount Path
			// +ui:placeholder=/data
			mountPath: =~"^/"
			// +usage=Longhorn StorageClass to make it on, such as one from the longhorn/v1alpha1/storage-class component
			// +ui:label=Storage Class
			// +ui:placeholder=longhorn
			storageClass: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Its size, such as 10Gi. A larger size later grows it, if the class allows expansion; Kubernetes refuses a smaller one. Default: 10Gi
			// +ui:label=Size
			// +ui:type=Memory
			size: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=ReadWriteOnce, one node at a time, or ReadWriteMany, shared over NFS through a Longhorn share manager: every node then needs an NFSv4.1 client (nfs-common). Default: ReadWriteOnce
			// +ui:label=Access Mode
			// +ui:optionLabel=ReadWriteOnce:One node (ReadWriteOnce)
			// +ui:optionLabel=ReadWriteMany:Shared (ReadWriteMany, NFS)
			accessMode: *"ReadWriteOnce" | "ReadWriteMany"
			// +usage=Filesystem, mounted at mountPath, or Block, a raw device at mountPath. Default: Filesystem
			// +ui:advanced
			// +ui:label=Volume Mode
			volumeMode: *"Filesystem" | "Block"
			// +usage=Mount it read-only
			// +ui:advanced
			// +ui:label=Read Only
			readOnly: *false | bool
			// +usage=Mount this directory of the volume rather than its root
			// +ui:advanced
			// +ui:label=Sub Path
			subPath?: string
			// +usage=Make it from existing data rather than empty: a VolumeSnapshot, a Longhorn snapshot or backup taken through a storage-class component's snapshot class, or another claim on Longhorn. Only read when the claim is made
			// +ui:advanced
			// +ui:label=Restore From
			restoreFrom?: {
				// +usage=A VolumeSnapshot in the component's namespace
				// +ui:label=Snapshot
				snapshot?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=A claim in the component's namespace, copied as it is now
				// +ui:label=Claim
				claim?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			}
			// +usage=Recurring jobs or groups this claim runs, beside its class's, by name
			// +ui:advanced
			// +ui:label=Recurring Jobs
			// +ui:rowKey=name
			recurringJobs?: [...{
				// +usage=The recurring job, or with group, the group
				// +ui:label=Name
				name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				// +usage=Name a group of recurring jobs rather than one
				// +ui:label=Group
				group: *false | bool
			}]
		}]
	}

	let Replicas = *context.output.spec.replicas | 1

	outputs: {
		for v in parameter.volumes {
			"pvc-\(v.name)": {
				apiVersion: "v1"
				kind:       "PersistentVolumeClaim"
				metadata: {
					name: v.name
					if v.recurringJobs != _|_ if len(v.recurringJobs) > 0 {
						labels: {
							"recurring-job.longhorn.io/source": "enabled"
							for j in v.recurringJobs {
								if j.group {"recurring-job-group.longhorn.io/\(j.name)": "enabled"}
								if !j.group {"recurring-job.longhorn.io/\(j.name)": "enabled"}
							}
						}
					}
				}
				spec: {
					accessModes: [v.accessMode]
					volumeMode:       v.volumeMode
					storageClassName: v.storageClass
					resources: requests: storage: v.size
					if v.restoreFrom != _|_ if v.restoreFrom.snapshot != _|_ {
						dataSource: {apiGroup: "snapshot.storage.k8s.io", kind: "VolumeSnapshot", name: v.restoreFrom.snapshot}
					}
					if v.restoreFrom != _|_ if v.restoreFrom.claim != _|_ {
						dataSource: {kind: "PersistentVolumeClaim", name: v.restoreFrom.claim}
					}
				}
			}
		}
	}

	patch: spec: template: spec: {
		// +patchKey=name
		volumes: [for v in parameter.volumes {name: "pvc-\(v.name)", persistentVolumeClaim: {claimName: v.name, if v.readOnly {readOnly: true}}}]
		containers: [{
			// +patchKey=name
			volumeMounts: [for v in parameter.volumes if v.volumeMode == "Filesystem" {
				name:      "pvc-\(v.name)"
				mountPath: v.mountPath
				if v.subPath != _|_ {subPath: v.subPath}
				if v.readOnly {readOnly: true}
			}]
			// +patchKey=name
			volumeDevices: [for v in parameter.volumes if v.volumeMode == "Block" {name: "pvc-\(v.name)", devicePath: v.mountPath}]
		}, ...]
	}

	errs: [
		for i, v in parameter.volumes for j, x in parameter.volumes if j > i if v.name == x.name {"volumes lists \(v.name) twice"},
		for i, v in parameter.volumes for j, x in parameter.volumes if j > i if v.mountPath == x.mountPath {"volumes \(v.name) and \(x.name) both mount at \(v.mountPath)"},
		for v in parameter.volumes if v.accessMode == "ReadWriteOnce" if Replicas > 1 {
			"volume \(v.name) is ReadWriteOnce, which one node mounts at a time, and the \(context.output.kind) runs \(Replicas) replicas: use accessMode ReadWriteMany, or one replica"
		},
		for v in parameter.volumes if v.restoreFrom != _|_ if v.restoreFrom.snapshot != _|_ if v.restoreFrom.claim != _|_ {"volume \(v.name) restores from both a snapshot and a claim: pick one"},
		for v in parameter.volumes if v.restoreFrom != _|_ if v.restoreFrom.snapshot == _|_ if v.restoreFrom.claim == _|_ {"volume \(v.name) sets restoreFrom without a snapshot or a claim"},
		for v in parameter.volumes if v.subPath != _|_ if v.volumeMode == "Block" {"volume \(v.name) is a Block device, which has no subPath"},
	]
}
