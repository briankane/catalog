"golden-image": {
	type:        "component"
	alias:       "Golden Image"
	description: "A CDI DataImportCron that keeps a golden image current: it imports a registry image on a schedule and points a DataSource of the component's name at the newest import, for VMs to clone. Removing the component stops the imports and leaves the newest one."
	attributes: {
		workload: {
			definition: {
				apiVersion: "cdi.kubevirt.io/v1beta1"
				kind:       "DataImportCron"
			}
			type: "dataimportcrons.cdi.kubevirt.io"
		}
		status: {
			healthPolicy: #"""
				$conds: *context.output.status.conditions | []
				isHealth: len([for c in $conds if c.type == "UpToDate" if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				$s: *context.output.status | {}
				$conds: *$s.conditions | []
				$up: [for c in $conds if c.type == "UpToDate" {c}]
				$last: *$s.lastImportedPVC.name | ""
				message: [
					if len($up) > 0 if $up[0].status == "True" if $last != "" {"Up to date: \($last)"},
					if len($up) > 0 if $up[0].status == "True" {"Up to date"},
					if len($up) > 0 if $up[0].message != _|_ if $up[0].message != "" {"Importing: \($up[0].message)"},
					"Waiting for the first import",
				][0]
				"""#
			details: #"""
				$s: *context.output.status | {}
				lastImport: *$s.lastImportedPVC.name | ""
				lastImported: *$s.lastImportTimestamp | ""
				digest: [if $s.currentImports != _|_ if len($s.currentImports) > 0 {*$s.currentImports[0].Digest | ""}, ""][0]
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "cdi.kubevirt.io/v1beta1"
		kind:       "DataImportCron"
		metadata: name: context.name
		spec: {
			managedDataSource: context.name
			schedule:          parameter.schedule
			importsToKeep:     parameter.keep
			garbageCollect:    "Outdated"
			template: spec: {
				source: registry: {
					url: parameter.registry
					if parameter.secretRef != _|_ {secretRef: parameter.secretRef}
					if parameter.certConfigMap != _|_ {certConfigMap: parameter.certConfigMap}
				}
				storage: {
					resources: requests: storage: parameter.size
					if parameter.storageClass != _|_ {storageClassName: parameter.storageClass}
					if parameter.accessModes != _|_ {accessModes: parameter.accessModes}
				}
			}
		}
	}

	parameter: {
		// +usage=The image to keep current, as docker://quay.io/containerdisks/fedora:latest. A new digest under the tag is a new import
		// +ui:label=Registry Image
		// +ui:placeholder=docker://quay.io/containerdisks/fedora:latest
		registry: =~"^docker://"
		// +usage=When to look for a new digest, as a cron schedule. Default: 0 3 * * *, every night at three
		// +ui:label=Schedule
		// +ui:type=Cron
		schedule: *"0 3 * * *" | string
		// +usage=Size of each import, at least the image's, such as 10Gi
		// +ui:label=Size
		// +ui:type=Memory
		size: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=How many imports to keep, the newest first, so VMs cloned from an older one can still be traced. Default: 3
		// +ui:label=Imports to Keep
		keep: *3 | int & >=1
		// +usage=StorageClass of the imports. Default: the cluster's default
		// +ui:label=Storage Class
		storageClass?: string
		// +usage=Access modes, where the StorageClass's StorageProfile doesn't give them
		// +ui:advanced
		// +ui:label=Access Modes
		accessModes?: [...("ReadWriteOnce" | "ReadWriteMany" | "ReadOnlyMany" | "ReadWriteOncePod")]
		// +usage=A Secret in this namespace with the registry's credentials, under the keys accessKeyId and secretKey
		// +ui:advanced
		// +ui:label=Credentials Secret
		secretRef?: string
		// +usage=A ConfigMap in this namespace holding the registry's CA certificate
		// +ui:advanced
		// +ui:label=CA ConfigMap
		certConfigMap?: string
	}
}
