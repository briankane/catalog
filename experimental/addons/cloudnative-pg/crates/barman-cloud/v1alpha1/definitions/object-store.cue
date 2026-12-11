"object-store": {
	type:        "component"
	alias:       "Barman Cloud Object Store"
	description: "Where Postgres clusters archive their WAL and keep their backups, through the Barman Cloud Plugin: an S3, Google Cloud Storage or Azure Blob Storage location, its credentials read from a Secret or the pod's cloud identity, and how long backups are kept."
	attributes: {
		workload: {
			definition: {
				apiVersion: "barmancloud.cnpg.io/v1"
				kind:       "ObjectStore"
			}
			type: "objectstores.barmancloud.cnpg.io"
		}
		status: {
			// The plugin reports each server's recovery window; a failure newer than the last success means the newest
			// backup failed. RFC 3339 times in UTC compare as text.
			healthPolicy: #"""
				_w: *context.output.status.serverRecoveryWindow | {}
				isHealth: len([for s, w in _w if w.lastFailedBackupTime != _|_ if w.lastFailedBackupTime > (*w.lastSuccessfulBackupTime | "") {s}]) == 0
				"""#
			customStatus: #"""
				import "strings"

				_w: *context.output.status.serverRecoveryWindow | {}
				_failed: [for s, w in _w if w.lastFailedBackupTime != _|_ if w.lastFailedBackupTime > (*w.lastSuccessfulBackupTime | "") {"Last backup of \(s) failed at \(w.lastFailedBackupTime)"}]
				_keep: *context.output.spec.retentionPolicy | "ever"
				_servers: [for s, _ in _w {s}]
				message: [
					if len(_failed) > 0 {strings.Join(_failed, "; ")},
					if len(_servers) > 0 {"Backups of \(strings.Join(_servers, ", ")), keeping \(_keep)"},
					"No backups yet, keeping \(_keep)",
				][0]
				"""#
			details: #"""
				import "strings"

				for s, w in *context.output.status.serverRecoveryWindow | {} {
					(s): strings.Join([
						if w.lastSuccessfulBackupTime != _|_ {"last backup \(w.lastSuccessfulBackupTime)"},
						if w.lastFailedBackupTime != _|_ {"last failure \(w.lastFailedBackupTime)"},
						if w.firstRecoverabilityPoint != _|_ {"recoverable from \(w.firstRecoverabilityPoint)"},
					], ", ")
				}
				"""#
		}
	}
}

template: {
	let C = parameter.credentials

	output: {
		apiVersion: "barmancloud.cnpg.io/v1"
		kind:       "ObjectStore"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		spec: {
			retentionPolicy: parameter.retention
			configuration: {
				destinationPath: parameter.destinationPath
				if parameter.endpointURL != _|_ {endpointURL: parameter.endpointURL}
				if parameter.endpointCA != _|_ {endpointCA: {name: parameter.endpointCA.secret, key: parameter.endpointCA.key}}
				if C.s3 != _|_ {
					s3Credentials: {
						accessKeyId: {name: C.s3.secret, key: C.s3.accessKeyId}
						secretAccessKey: {name: C.s3.secret, key: C.s3.secretAccessKey}
						if C.s3.region != _|_ {region: {name: C.s3.secret, key: C.s3.region}}
					}
				}
				if C.iamRole != _|_ {s3Credentials: inheritFromIAMRole: true}
				if C.azure != _|_ {azureCredentials: connectionString: {name: C.azure.secret, key: C.azure.connectionString}}
				if C.google != _|_ {googleCredentials: applicationCredentials: {name: C.google.secret, key: C.google.key}}
				if C.googleWorkloadIdentity != _|_ {googleCredentials: gkeEnvironment: true}
				if parameter.compression != _|_ {
					wal: compression:  parameter.compression
					data: compression: parameter.compression
				}
			}
		}
	}

	parameter: {
		// +usage=Where backups and WAL go: s3://bucket/path, gs://bucket/path, or an Azure Blob Storage URL, https://<account>.blob.core.windows.net/<container>/path. Each cluster archives under a folder of its own name
		// +ui:label=Destination Path
		// +ui:placeholder=s3://backups/postgres
		destinationPath: =~"^(s3|gs)://[^/]+|^https://[^/]+/[^/]+"
		// +usage=The S3 endpoint, for a store other than AWS, such as MinIO or SeaweedFS
		// +ui:label=Endpoint URL
		// +ui:placeholder=https://s3.example.com
		endpointURL?: =~"^https?://"
		// +usage=A Secret in this namespace holding the CA the endpoint's certificate is signed by, where it isn't a public one
		// +ui:advanced
		// +ui:label=Endpoint CA
		endpointCA?: {
			// +usage=The Secret's name
			// +ui:label=Secret
			secret: string
			// +usage=The key holding the CA certificate. Default: ca.crt
			// +ui:label=Key
			key: *"ca.crt" | string
		}
		// +usage=How the plugin signs in to the store: keys from a Secret in this namespace, or the pod's own cloud identity
		// +ui:oneOf
		// +ui:label=Credentials
		credentials: close({
			// +usage=S3 keys from a Secret in this namespace, named by its keys
			// +ui:label=S3 Keys
			s3: {
				// +usage=The Secret holding the keys
				// +ui:label=Secret
				secret: string
				// +usage=The key holding the access key ID. Default: ACCESS_KEY_ID
				// +ui:label=Access Key ID Key
				accessKeyId: *"ACCESS_KEY_ID" | string
				// +usage=The key holding the secret access key. Default: ACCESS_SECRET_KEY
				// +ui:label=Secret Access Key Key
				secretAccessKey: *"ACCESS_SECRET_KEY" | string
				// +usage=The key holding the region, where the store needs one
				// +ui:label=Region Key
				region?: string
			}
		}) | close({
			// +usage=AWS credentials from the pod's identity, such as IAM Roles for Service Accounts or EKS Pod Identity
			// +ui:label=AWS IAM Role
			iamRole: true
		}) | close({
			// +usage=An Azure Storage connection string from a Secret in this namespace
			// +ui:label=Azure
			azure: {
				// +usage=The Secret holding the connection string
				// +ui:label=Secret
				secret: string
				// +usage=The key holding it. Default: AZURE_CONNECTION_STRING
				// +ui:label=Connection String Key
				connectionString: *"AZURE_CONNECTION_STRING" | string
			}
		}) | close({
			// +usage=A Google service account key from a Secret in this namespace
			// +ui:label=Google
			google: {
				// +usage=The Secret holding the key file
				// +ui:label=Secret
				secret: string
				// +usage=The key holding the JSON key file. Default: credentials.json
				// +ui:label=Key
				key: *"credentials.json" | string
			}
		}) | close({
			// +usage=Google credentials from GKE Workload Identity
			// +ui:label=GKE Workload Identity
			googleWorkloadIdentity: true
		})
		// +usage=How long backups are kept, as a number and d, w or m (days, weeks, months). Older backups, and the WAL only they need, are deleted. Default: 30d
		// +ui:label=Retention
		// +ui:placeholder=30d
		retention: *"30d" | =~"^[1-9][0-9]*[dwm]$"
		// +usage=Compress WAL and backups before upload. Default: none
		// +ui:advanced
		// +ui:label=Compression
		compression?: "gzip" | "bzip2" | "snappy" | "lz4" | "zstd"
	}
}
