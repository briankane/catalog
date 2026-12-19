"backup-target": {
	type:        "component"
	alias:       "Longhorn Backup Target"
	description: "A Longhorn backup target besides the default one: an S3 bucket, NFS export, SMB share or Azure container that StorageClasses and recurring jobs send backups to by name. Made from vela-system only, as Longhorn keeps it in longhorn-system."
	attributes: {
		workload: {
			definition: {
				apiVersion: "longhorn.io/v1beta2"
				kind:       "BackupTarget"
			}
			type: "backuptargets.longhorn.io"
		}
		status: {
			healthPolicy: #"""
				isHealth: (*context.output.status.available | false) == true
				"""#
			customStatus: #"""
				$s: *context.output.status | {}
				$conds: *$s.conditions | []
				$why: [for c in $conds if c.status == "True" if c.message != _|_ if c.message != "" {c.message}]
				message: [
					if (*$s.available | false) {"Available: \(parameter.url)"},
					if len($why) > 0 {"Unavailable: \($why[0])"},
					"Waiting for Longhorn to reach \(parameter.url)",
				][0]
				"""#
			details: #"""
				url: parameter.url
				available: *context.output.status.available | false
				lastSynced: *context.output.status.lastSyncedAt | ""
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=Where backups go: s3://bucket@region/path, nfs://server:/path, cifs://server/share or azblob://container@core.windows.net/path
		// +ui:label=URL
		// +ui:placeholder=s3://backups@us-east-1/longhorn
		url: =~"^(s3|nfs|cifs|azblob)://.+"
		// +usage=Secret in longhorn-system with the target's credentials, which you make: for S3, the keys AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY and, for a store other than AWS, AWS_ENDPOINTS
		// +ui:label=Credential Secret
		// +ui:placeholder=longhorn-offsite-credentials
		credentialSecret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=How often Longhorn checks the target for new backups, such as 5m; 0s stops it. Default: 5m
		// +ui:label=Poll Interval
		// +ui:type=Duration
		pollInterval: *"5m" | =~"^([0-9]+h)?([0-9]+m)?([0-9]+s)?$"
	}

	output: {
		apiVersion: "longhorn.io/v1beta2"
		kind:       "BackupTarget"
		metadata: {name: context.name, namespace: "longhorn-system"}
		spec: {
			backupTargetURL: parameter.url
			credentialSecret: *parameter.credentialSecret | ""
			pollInterval: parameter.pollInterval
		}
	}

	errs: [
		if context.appNamespace != "vela-system" {"a backup target lives in longhorn-system and receives any volume's backups that name it, so only an Application in vela-system makes one"},
		if context.name == "default" {"default is the addon's own backup target, set by its backupTarget parameter: name this one something else"},
	]
}
