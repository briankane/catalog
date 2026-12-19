"scheduled-backup": {
	type:        "trait"
	alias:       "Valkey Scheduled Backup"
	description: "Backs up the Valkey on a schedule, an RDB file per shard to a bucket in any S3-compatible store, keeping the latest backups as objects in the cluster. The store's keys come from a Secret you name."
	attributes: {
		appliesToWorkloads: ["valkeys.hyperspike.io"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				$s: *context.outputs["scheduled-backup"].status | {}
				$bad: [for c in *$s.conditions | [] if c.type == "Ready" if c.status == "False" {c}]
				isHealth: len($bad) == 0
				"""#
			customStatus: #"""
				$s: *context.outputs["scheduled-backup"].status | {}
				$bad: [for c in *$s.conditions | [] if c.type == "Ready" if c.status == "False" {c}]
				message: [
					if len($bad) > 0 {"Schedule refused: \(*$bad[0].message | "see kubectl describe valkeyscheduledbackup")"},
					if $s.lastBackup != _|_ {"Last backup \($s.lastBackup); next at \(*$s.nextScheduleTime | "the next time the schedule fires")"},
					"Backing up on \(parameter.schedule); none taken yet",
				][0]
				"""#
			details: #"""
				$s: *context.outputs["scheduled-backup"].status | {}
				lastBackup: *$s.lastBackup | ""
				nextBackup: *$s.nextScheduleTime | ""
				"""#
		}
	}
}

template: {
	outputs: "scheduled-backup": {
		apiVersion: "hyperspike.io/v1"
		kind:       "ValkeyScheduledBackup"
		metadata: name: "\(context.name)-backup"
		spec: {
			schedule: parameter.schedule
			keep:     parameter.keep
			suspend:  parameter.suspend
			template: {
				valkeyName: context.name
				destination: s3: {
					bucket: parameter.bucket
					if parameter.endpoint != _|_ {endpoint: parameter.endpoint}
					if parameter.region != _|_ {region: parameter.region}
					if parameter.prefix != _|_ {prefix: parameter.prefix}
					insecure: parameter.insecure
					if parameter.credentials != _|_ {credentialsSecret: name: parameter.credentials.secret}
				}
				if parameter.serviceAccount != _|_ {serviceAccountName: parameter.serviceAccount}
			}
		}
	}

	parameter: {
		// +usage=When to back up, a cron expression in the operator's time zone (UTC unless set otherwise), such as 0 3 * * * for every day at 03:00
		// +ui:label=Schedule
		// +ui:type=Cron
		// +ui:placeholder=0 3 * * *
		schedule: =~"^(@(hourly|daily|weekly|monthly|yearly|every [0-9]+[smh])|\\S+ \\S+ \\S+ \\S+ \\S+)$"
		// +usage=How many completed backups to keep as objects in the cluster. Older ones are deleted there; their files stay in the bucket, for its lifecycle rules to expire. Default: 7
		// +ui:label=Keep
		keep: *7 | int & >=1
		// +usage=Take no new backups until switched back
		// +ui:advanced
		// +ui:label=Suspend
		suspend: *false | bool
		// +usage=Bucket that holds the backups. Each backup's objects are under prefix, then the namespace, then the backup's name
		// +ui:label=Bucket
		bucket: =~"^[a-z0-9][-a-z0-9.]{1,61}[a-z0-9]$"
		// +usage=The store's host, with a port if it isn't 443 (or 80 with insecure), such as seaweedfs-s3.seaweedfs:8333. Default: s3.amazonaws.com
		// +ui:label=Endpoint
		// +ui:placeholder=s3.amazonaws.com
		endpoint?: =~"^[^/\\s:]+(:[0-9]+)?$"
		// +usage=Region of the bucket, for stores that need one
		// +ui:label=Region
		region?: string
		// +usage=Put in front of every object's key
		// +ui:label=Prefix
		prefix?: string
		// +usage=Talk to the store over plain HTTP, for one inside the cluster
		// +ui:advanced
		// +ui:label=Insecure
		insecure: *false | bool
		// +usage=The Secret holding the store's keys, in the Application's namespace, under AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY (and AWS_SESSION_TOKEN where used). Default: none, for a backup Job whose service account the store trusts
		// +ui:label=Credentials
		credentials?: {
			// +usage=Name of the Secret
			// +ui:label=Secret
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}
		// +usage=Service account to run each backup Job as, for a store that trusts it, such as through an IAM role
		// +ui:advanced
		// +ui:label=Service Account
		serviceAccount?: string
	}
}
