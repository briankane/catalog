import (
	"encoding/json"
	"strings"
)

"storage-class": {
	type:        "component"
	alias:       "Longhorn Storage Class"
	description: "A StorageClass for Longhorn volumes, with how many copies each keeps, where they run and which recurring jobs take them, and optionally a VolumeSnapshotClass for their snapshots and backups. Made from vela-system only, as both are cluster-wide."
	attributes: {
		workload: {
			definition: {
				apiVersion: "storage.k8s.io/v1"
				kind:       "StorageClass"
			}
			type: "storageclasses.storage.k8s.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.metadata.name | "") != ""
				"""#
			customStatus: #"""
				$p: *context.output.parameters | {}
				$snap: *context.outputs["snapshot-class"].metadata.name | ""
				message: [
					if $snap != "" {"Ready: \(*context.output.metadata.name | context.name) keeps \(*$p.numberOfReplicas | "3") copies of each volume; snapshots through \($snap)"},
					"Ready: \(*context.output.metadata.name | context.name) keeps \(*$p.numberOfReplicas | "3") copies of each volume",
				][0]
				"""#
			details: #"""
				storageClass: *context.output.metadata.name | context.name
				snapshotClass: *context.outputs["snapshot-class"].metadata.name | ""
				replicas: *context.output.parameters.numberOfReplicas | "3"
				dataEngine: *context.output.parameters.dataEngine | "v1"
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=The StorageClass's name. Default: the component's name
		// +ui:label=Name
		// +ui:placeholder=longhorn-fast
		name?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Copies Longhorn keeps of each volume, each on its own node. Default: 3
		// +ui:label=Replicas
		replicas: *3 | int & >=1 & <=20
		// +usage=Whether a copy stays on the node the volume is used on: disabled, best-effort (one copy follows the pod when it can) or strict-local (one copy only, on that node: needs replicas 1). Default: disabled
		// +ui:label=Data Locality
		// +ui:optionLabel=disabled:Disabled
		// +ui:optionLabel=best-effort:Best effort
		// +ui:optionLabel=strict-local:Strict local
		dataLocality: *"disabled" | "best-effort" | "strict-local"
		// +usage=Make it the cluster's default StorageClass. Default: off, so it never takes claims meant for another, such as rook-ceph's
		// +ui:label=Default
		default: *false | bool
		// +usage=What happens to a volume when its claim goes: Delete removes it and its data, Retain keeps it. Default: Delete
		// +ui:label=Reclaim Policy
		reclaimPolicy: *"Delete" | "Retain"
		// +usage=Filesystem made on each volume. Default: ext4
		// +ui:label=Filesystem
		// +ui:optionLabel=ext4:ext4
		// +ui:optionLabel=xfs:XFS
		fsType: *"ext4" | "xfs"
		// +usage=Let claims grow. Default: true
		// +ui:label=Allow Expansion
		allowExpansion: *true | bool
		// +usage=When a volume is made: Immediate, or WaitForFirstConsumer, once a pod using the claim is scheduled, which strict-local data locality wants. Default: Immediate
		// +ui:advanced
		// +ui:label=Volume Binding Mode
		volumeBindingMode: *"Immediate" | "WaitForFirstConsumer"
		// +usage=Data engine: v1 (iSCSI), or v2 (SPDK), which needs the addon's v2DataEngine on; Longhorn refuses a v2 volume otherwise. Default: v1
		// +ui:advanced
		// +ui:label=Data Engine
		// +ui:optionLabel=v1:V1 (iSCSI)
		// +ui:optionLabel=v2:V2 (SPDK)
		dataEngine: *"v1" | "v2"
		// +usage=Recurring jobs or job groups every volume of the class runs, by name, as the recurring-job component names them. A claim can join more with the backup-policy trait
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
		// +usage=Backup target the class's backups go to, a BackupTarget's name such as one from the backup-target component. Default: default, the addon's backupTarget
		// +ui:advanced
		// +ui:label=Backup Target
		backupTarget?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=Keep the volumes on disks with all these Longhorn disk tags
		// +ui:advanced
		// +ui:label=Disk Tags
		diskTags?: [...string]
		// +usage=Keep the volumes on nodes with all these Longhorn node tags
		// +ui:advanced
		// +ui:label=Node Tags
		nodeTags?: [...string]
		// +usage=Encrypt every volume of the class with dm-crypt, by the key in a Secret you make (keys CRYPTO_KEY_VALUE and CRYPTO_KEY_PROVIDER: secret). The node reads it when it mounts a volume; no controller reads it. Every node needs dm_crypt and cryptsetup
		// +ui:advanced
		// +ui:label=Encryption
		encryption?: {
			// +usage=The Secret holding the key
			// +ui:label=Secret
			// +ui:placeholder=longhorn-crypto
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Its namespace. Default: longhorn-system
			// +ui:label=Namespace
			namespace: *"longhorn-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=A VolumeSnapshotClass for the class's volumes, so claims take snapshots or backups through Kubernetes. Needs the VolumeSnapshot CRDs and a snapshot controller: the snapshot-controller addon
		// +ui:label=Snapshot Class
		snapshotClass?: {
			// +usage=Its name. Default: the StorageClass's
			// +ui:label=Name
			name?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=What a VolumeSnapshot of it makes: snap, a snapshot kept beside the volume in the cluster, or bak, a backup to the backup target, which outlives the cluster. Default: snap
			// +ui:label=Type
			// +ui:optionLabel=snap:Snapshot in the cluster
			// +ui:optionLabel=bak:Backup to the target
			type: *"snap" | "bak"
			// +usage=Make it the default VolumeSnapshotClass for Longhorn's driver. Default: false
			// +ui:label=Default
			default: *false | bool
			// +usage=What happens to the snapshot or backup when its VolumeSnapshot goes. Default: Delete
			// +ui:label=Deletion Policy
			deletionPolicy: *"Delete" | "Retain"
		}
	}

	let Name = [if parameter.name != _|_ {parameter.name}, context.name][0]
	let Jobs = *parameter.recurringJobs | []

	output: {
		apiVersion: "storage.k8s.io/v1"
		kind:       "StorageClass"
		metadata: {
			name: Name
			if parameter.default {annotations: "storageclass.kubernetes.io/is-default-class": "true"}
		}
		provisioner: "driver.longhorn.io"
		parameters: {
			numberOfReplicas:    "\(parameter.replicas)"
			staleReplicaTimeout: "30"
			dataLocality:        parameter.dataLocality
			fsType:              parameter.fsType
			dataEngine:          parameter.dataEngine
			if len(Jobs) > 0 {recurringJobSelector: json.Marshal([for j in Jobs {name: j.name, isGroup: j.group}])}
			if parameter.backupTarget != _|_ {backupTargetName: parameter.backupTarget}
			if parameter.diskTags != _|_ if len(parameter.diskTags) > 0 {diskSelector: strings.Join(parameter.diskTags, ",")}
			if parameter.nodeTags != _|_ if len(parameter.nodeTags) > 0 {nodeSelector: strings.Join(parameter.nodeTags, ",")}
			// Node-side references only: the node reads the key when it stages, publishes or grows a volume, and the
			// CSI controller, which the addon leaves without Secret access, needs none.
			if parameter.encryption != _|_ {
				encrypted:                                        "true"
				"csi.storage.k8s.io/node-stage-secret-name":      parameter.encryption.secret
				"csi.storage.k8s.io/node-stage-secret-namespace": parameter.encryption.namespace
				"csi.storage.k8s.io/node-publish-secret-name":      parameter.encryption.secret
				"csi.storage.k8s.io/node-publish-secret-namespace": parameter.encryption.namespace
				"csi.storage.k8s.io/node-expand-secret-name":       parameter.encryption.secret
				"csi.storage.k8s.io/node-expand-secret-namespace":  parameter.encryption.namespace
			}
		}
		allowVolumeExpansion: parameter.allowExpansion
		reclaimPolicy:        parameter.reclaimPolicy
		volumeBindingMode:    parameter.volumeBindingMode
	}
	outputs: {
		if parameter.snapshotClass != _|_ {
			"snapshot-class": {
				apiVersion: "snapshot.storage.k8s.io/v1"
				kind:       "VolumeSnapshotClass"
				metadata: {
					name: [if parameter.snapshotClass.name != _|_ {parameter.snapshotClass.name}, Name][0]
					if parameter.snapshotClass.default {annotations: "snapshot.storage.kubernetes.io/is-default-class": "true"}
				}
				driver: "driver.longhorn.io"
				parameters: type: parameter.snapshotClass.type
				deletionPolicy: parameter.snapshotClass.deletionPolicy
			}
		}
	}

	errs: [
		if context.appNamespace != "vela-system" {"a StorageClass and a VolumeSnapshotClass are cluster-wide, so only an Application in vela-system makes them: whoever writes one decides where every claim on it keeps its data"},
		if parameter.dataLocality == "strict-local" if parameter.replicas != 1 {"dataLocality strict-local keeps one copy, on the node the volume is used on: set replicas 1, or use best-effort"},
		for i, j in Jobs for k, x in Jobs if k > i if j.name == x.name if j.group == x.group {"recurringJobs lists \(j.name) twice"},
	]
}
