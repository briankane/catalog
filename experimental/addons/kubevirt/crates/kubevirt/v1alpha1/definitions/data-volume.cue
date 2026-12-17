"data-volume": {
	type:        "component"
	alias:       "Data Volume"
	description: "A CDI DataVolume: a PersistentVolumeClaim filled from a registry image, a URL, another claim, an upload or nothing, for VMs to boot from or mount. Removing the component deletes the DataVolume and its claim."
	attributes: {
		workload: {
			definition: {
				apiVersion: "cdi.kubevirt.io/v1beta1"
				kind:       "DataVolume"
			}
			type: "datavolumes.cdi.kubevirt.io"
		}
		status: {
			// Filled, ready for an upload, or waiting for its first VM on storage that binds where the VM lands.
			healthPolicy: #"""
				$phase: *context.output.status.phase | ""
				isHealth: $phase == "Succeeded" || $phase == "WaitForFirstConsumer" || $phase == "PendingPopulation" || $phase == "UploadReady"
				"""#
			customStatus: #"""
				$s: *context.output.status | {}
				$phase: *$s.phase | "Pending"
				$progress: *$s.progress | ""
				$conds: *$s.conditions | []
				// CDI reports why it can't go on in Running, or, before it starts, in Bound: a claim it can't make.
				$failing: [for t in ["Running", "Bound"] for c in $conds if c.type == t if c.status == "False" if c.message != _|_ if c.message != "" {c}]
				message: [
					if $phase == "Succeeded" {"Ready"},
					if $phase == "WaitForFirstConsumer" || $phase == "PendingPopulation" {"Waiting for a VM to use it: its storage binds where the VM runs"},
					if $phase == "UploadReady" {"Ready for an upload with virtctl image-upload"},
					if $phase == "Failed" && len($failing) > 0 {"Failed: \($failing[0].message)"},
					if $progress != "" && $progress != "N/A" {"\($phase), \($progress)"},
					if len($failing) > 0 {"\($phase): \($failing[0].message)"},
					$phase,
				][0]
				"""#
			details: #"""
				phase: *context.output.status.phase | "Pending"
				progress: *context.output.status.progress | ""
				"""#
		}
	}
}

template: {
	let S = parameter.source

	output: {
		apiVersion: "cdi.kubevirt.io/v1beta1"
		kind:       "DataVolume"
		metadata: name: context.name
		spec: {
			source: {
				if S.registry != _|_ {
					registry: {
						url: S.registry.url
						if S.registry.secretRef != _|_ {secretRef: S.registry.secretRef}
						if S.registry.certConfigMap != _|_ {certConfigMap: S.registry.certConfigMap}
					}
				}
				if S.http != _|_ {
					http: {
						url: S.http.url
						if S.http.secretRef != _|_ {secretRef: S.http.secretRef}
						if S.http.certConfigMap != _|_ {certConfigMap: S.http.certConfigMap}
					}
				}
				if S.clone != _|_ {
					pvc: {
						name:      S.clone.name
						namespace: [if S.clone.namespace != _|_ {S.clone.namespace}, context.namespace][0]
					}
				}
				if S.blank != _|_ {blank: {}}
				if S.upload != _|_ {upload: {}}
			}
			storage: {
				resources: requests: storage: parameter.size
				if parameter.storageClass != _|_ {storageClassName: parameter.storageClass}
				if parameter.accessModes != _|_ {accessModes: parameter.accessModes}
				if parameter.volumeMode != _|_ {volumeMode: parameter.volumeMode}
			}
		}
	}

	parameter: {
		// +usage=What fills the volume: a registry image, a file at a URL, a copy of another claim, nothing, or an upload
		// +ui:label=Source
		// +ui:oneOf
		source: close({
			// +usage=A disk image in a container image
			// +ui:label=Registry
			registry: close({
				// +usage=The image, as docker://quay.io/containerdisks/fedora:latest
				// +ui:label=URL
				// +ui:placeholder=docker://quay.io/containerdisks/fedora:latest
				url: =~"^(docker|oci-archive)://"
				// +usage=A Secret in this namespace with the registry's credentials, under the keys accessKeyId and secretKey
				// +ui:advanced
				// +ui:label=Credentials Secret
				secretRef?: string
				// +usage=A ConfigMap in this namespace holding the registry's CA certificate
				// +ui:advanced
				// +ui:label=CA ConfigMap
				certConfigMap?: string
			})
		}) | close({
			// +usage=A qcow2, raw or iso file at a URL, compressed or not
			// +ui:label=URL
			http: close({
				// +usage=The file's URL
				// +ui:label=URL
				// +ui:placeholder=https://download.cirros-cloud.net/0.6.3/cirros-0.6.3-x86_64-disk.img
				url: =~"^https?://"
				// +usage=A Secret in this namespace with the server's credentials, under the keys accessKeyId and secretKey
				// +ui:advanced
				// +ui:label=Credentials Secret
				secretRef?: string
				// +usage=A ConfigMap in this namespace holding the server's CA certificate
				// +ui:advanced
				// +ui:label=CA ConfigMap
				certConfigMap?: string
			})
		}) | close({
			// +usage=A copy of another PersistentVolumeClaim
			// +ui:label=Clone
			clone: close({
				// +usage=The claim to copy
				// +ui:label=Name
				name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=Its namespace. Default: this one
				// +ui:label=Namespace
				namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			})
		}) | close({
			// +usage=An empty volume
			// +ui:label=Blank
			blank: close({})
		}) | close({
			// +usage=A volume waiting for an upload with virtctl image-upload
			// +ui:label=Upload
			upload: close({})
		})
		// +usage=Size of the volume, at least the image's, such as 10Gi
		// +ui:label=Size
		// +ui:type=Memory
		size: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass of the volume. Default: the cluster's default
		// +ui:label=Storage Class
		storageClass?: string
		// +usage=Access modes, where the StorageClass's StorageProfile doesn't give them
		// +ui:advanced
		// +ui:label=Access Modes
		accessModes?: [...("ReadWriteOnce" | "ReadWriteMany" | "ReadOnlyMany" | "ReadWriteOncePod")]
		// +usage=Filesystem or Block, where the StorageProfile doesn't give it
		// +ui:advanced
		// +ui:label=Volume Mode
		volumeMode?: "Filesystem" | "Block"
	}
}
