import "vela/test"

_store: {
	definition: "barman-cloud/v1alpha1/object-store"
	context: {name: "s3-store", namespace: "shop", appName: "shop"}
}

"an S3 store with keys from a Secret, keeping 30 days": test.#ComponentRender & _store & {
	parameter: {
		destinationPath: "s3://backups/shop"
		endpointURL:     "http://seaweedfs-s3.storage.svc:8333"
		credentials: s3: secret: "backup-keys"
	}
	expect: output: {
		apiVersion: "barmancloud.cnpg.io/v1"
		kind:       "ObjectStore"
		metadata: {name: "s3-store", namespace: "shop"}
		spec: {
			retentionPolicy: "30d"
			configuration: {
				destinationPath: "s3://backups/shop"
				endpointURL:     "http://seaweedfs-s3.storage.svc:8333"
				s3Credentials: {
					accessKeyId: {name: "backup-keys", key: "ACCESS_KEY_ID"} @exact()
					secretAccessKey: {name: "backup-keys", key: "ACCESS_SECRET_KEY"} @exact()
				} @exact()
				endpointCA?: _|_
				wal?:        _|_
				data?:       _|_
			} @exact()
		} @exact()
	}
}

"the Secret's key names and a region key": test.#ComponentRender & _store & {
	parameter: {
		destinationPath: "s3://backups/shop"
		credentials: s3: {secret: "bucket-shop", accessKeyId: "accessKey", secretAccessKey: "secretKey", region: "region"}
	}
	expect: output: spec: configuration: {
		s3Credentials: {
			accessKeyId: {name: "bucket-shop", key: "accessKey"}
			secretAccessKey: {name: "bucket-shop", key: "secretKey"}
			region: {name: "bucket-shop", key: "region"}
		} @exact()
	}
}

"iamRole takes credentials from the pod's identity": test.#ComponentRender & _store & {
	parameter: {destinationPath: "s3://backups/shop", credentials: iamRole: true}
	expect: output: spec: configuration: {
		s3Credentials: {inheritFromIAMRole: true} @exact()
	}
}

"azure takes a connection string from a Secret": test.#ComponentRender & _store & {
	parameter: {destinationPath: "https://acct.blob.core.windows.net/backups", credentials: azure: secret: "azure-backup"}
	expect: output: spec: configuration: {
		azureCredentials: {connectionString: {name: "azure-backup", key: "AZURE_CONNECTION_STRING"} @exact()} @exact()
		s3Credentials?: _|_
	}
}

"google takes a service account key from a Secret": test.#ComponentRender & _store & {
	parameter: {destinationPath: "gs://backups/shop", credentials: google: secret: "gcs-backup"}
	expect: output: spec: configuration: {
		googleCredentials: {applicationCredentials: {name: "gcs-backup", key: "credentials.json"} @exact()} @exact()
	}
}

"google workload identity takes no Secret": test.#ComponentRender & _store & {
	parameter: {destinationPath: "gs://backups/shop", credentials: googleWorkloadIdentity: true}
	expect: output: spec: configuration: {
		googleCredentials: {gkeEnvironment: true} @exact()
	}
}

"retention, compression and a CA": test.#ComponentRender & _store & {
	parameter: {
		destinationPath: "s3://backups/shop"
		credentials: s3: secret: "backup-keys"
		retention:   "8w"
		compression: "snappy"
		endpointCA: secret: "store-ca"
	}
	expect: output: spec: {
		retentionPolicy: "8w"
		configuration: {
			wal: {compression: "snappy"} @exact()
			data: {compression: "snappy"} @exact()
			endpointCA: {name: "store-ca", key: "ca.crt"} @exact()
		}
	}
}

"refuses a retention Barman can't read": test.#ComponentRender & _store & {
	parameter: {destinationPath: "s3://backups/shop", credentials: iamRole: true, retention: "30 days"}
	expect: error: =~"30 days"
}

"refuses a destination that isn't s3, gs or an Azure URL": test.#ComponentRender & _store & {
	parameter: {destinationPath: "/backups", credentials: iamRole: true}
	expect: error: =~"/backups"
}

"healthy with nothing backed up yet": test.#ComponentStatus & _store & {
	parameter: {destinationPath: "s3://backups/shop", credentials: iamRole: true}
	expect: {
		healthy: true
		message: "No backups yet, keeping 30d"
	}
}

"each server's last backup": test.#ComponentStatus & _store & {
	parameter: {destinationPath: "s3://backups/shop", credentials: iamRole: true}
	observed: output: status: serverRecoveryWindow: {
		"orders-db": {firstRecoverabilityPoint: "2026-12-10T09:00:00Z", lastSuccessfulBackupTime: "2026-12-11T09:00:00Z"}
		"users-db": {firstRecoverabilityPoint: "2026-12-10T09:00:00Z", lastSuccessfulBackupTime: "2026-12-11T08:00:00Z"}
	}
	expect: {
		healthy: true
		message: "Backups of orders-db, users-db, keeping 30d"
		details: {
			"orders-db": "last backup 2026-12-11T09:00:00Z, recoverable from 2026-12-10T09:00:00Z"
			"users-db":  "last backup 2026-12-11T08:00:00Z, recoverable from 2026-12-10T09:00:00Z"
		}
	}
}

"unhealthy when a server's newest backup failed": test.#ComponentStatus & _store & {
	parameter: {destinationPath: "s3://backups/shop", credentials: iamRole: true}
	observed: output: status: serverRecoveryWindow: "orders-db": {lastSuccessfulBackupTime: "2026-12-10T09:00:00Z", lastFailedBackupTime: "2026-12-11T09:00:00Z"}
	expect: {
		healthy: false
		message: "Last backup of orders-db failed at 2026-12-11T09:00:00Z"
	}
}
