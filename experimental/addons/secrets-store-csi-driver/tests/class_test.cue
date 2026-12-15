import "vela/test"

_class: {
	definition: "secrets-store/v1alpha1/class"
	context: {name: "shop-db", namespace: "shop"}
}

"a class named for the component, with the source's provider and parameters": test.#ComponentRender & _class & {
	parameter: source: openbao: objects: [{name: "password", key: "db", field: "password"}]
	expect: output: {
		apiVersion: "secrets-store.csi.x-k8s.io/v1"
		kind:       "SecretProviderClass"
		metadata: name: "shop-db"
		spec: {
			provider: "openbao"
			parameters: {
				roleName: "apps"
				objects: """
					- objectName: password
					  secretKey: password
					  secretPath: secret/data/apps/shop/db

					"""
			} @exact()
		} @exact()
	}
}

"azure, aws, gcp and custom render as the volume trait renders them": test.#ComponentRender & _class & {
	parameter: source: azure: {vaultName: "shop-kv", tenantId: "t", clientId: "c", objects: [{name: "db-password"}]}
	expect: output: spec: {
		provider: "azure"
		parameters: {
			keyvaultName:   "shop-kv"
			tenantId:       "t"
			clientID:       "c"
			usePodIdentity: "false"
			objects: """
				array:
				  - |
				    objectName: db-password
				    objectType: secret

				"""
		} @exact()
	}
}

"aws": test.#ComponentRender & _class & {
	parameter: source: aws: {region: "eu-west-1", objects: [{name: "shop-db"}]}
	expect: output: spec: {provider: "aws", parameters: {region: "eu-west-1", objects: "- objectName: shop-db\n  objectType: secretsmanager\n"} @exact()}
}

"gcp": test.#ComponentRender & _class & {
	parameter: source: gcp: objects: [{name: "projects/shop/secrets/db/versions/2", path: "db"}]
	expect: output: spec: {provider: "gcp", parameters: {secrets: "- resourceName: projects/shop/secrets/db/versions/2\n  path: db\n"} @exact()}
}

"custom": test.#ComponentRender & _class & {
	parameter: source: custom: {provider: "conjur", parameters: conjur_url: "https://conjur.example.com"}
	expect: output: spec: {provider: "conjur", parameters: {conjur_url: "https://conjur.example.com"} @exact()}
}

"secrets has the driver write Secrets from a mounting pod's objects": test.#ComponentRender & _class & {
	parameter: {
		source: openbao: objects: [{name: "password", key: "db", field: "password"}]
		secrets: [{name: "shop-db", keys: [{key: "DB_PASSWORD", object: "password"}]}]
	}
	expect: output: spec: secretObjects: [{secretName: "shop-db", type: "Opaque", data: [{key: "DB_PASSWORD", objectName: "password"}]}] @exact()
}

"refuses an empty source": test.#ComponentRender & _class & {
	parameter: source: gcp: objects: []
	expect: error: =~"source.gcp.objects is empty: name at least one secret to mount"
}

"refuses two objects with one file name": test.#ComponentRender & _class & {
	parameter: source: openbao: objects: [{name: "pw", key: "db", field: "password"}, {name: "pw", key: "cache", field: "password"}]
	expect: error: =~"two objects would both be the file pw"
}

"refuses azure workload identity without a client ID": test.#ComponentRender & _class & {
	parameter: source: azure: {vaultName: "shop-kv", tenantId: "t", objects: [{name: "db"}]}
	expect: error: =~"source.azure: workload identity needs clientId"
}

"refuses a custom parameter that would hold a credential": test.#ComponentRender & _class & {
	parameter: source: custom: {provider: "conjur", parameters: {Password: "x"}}
	expect: error: =~"source.custom.parameters.Password looks like a credential"
}

"refuses a Secret key naming an object the class doesn't mount": test.#ComponentRender & _class & {
	parameter: {
		source: aws: objects: [{name: "shop-db"}]
		secrets: [{name: "shop-db", keys: [{key: "DB", object: "db"}]}]
	}
	expect: error: =~"secrets: shop-db's key DB reads db, which isn't one of the objects mounted: shop-db"
}

"refuses existing, which only the volume trait takes": test.#ComponentRender & _class & {
	parameter: source: existing: class: "x"
	expect: error: =~"existing"
}

"healthy once applied, saying how to mount it": test.#ComponentStatus & _class & {
	parameter: source: openbao: objects: [{name: "password", key: "db", field: "password"}, {name: "username", key: "db", field: "username"}]
	expect: {
		healthy: true
		message: "Provider openbao, 2 objects; mount it with secrets-store/v1alpha1/volume, source existing, class shop-db"
		details: {provider: "openbao", class: "shop-db", objects: "password,username"} @exact()
	}
}

"says the Secrets it has the driver write": test.#ComponentStatus & _class & {
	parameter: {
		source: aws: objects: [{name: "shop-db"}]
		secrets: [{name: "shop-db", keys: [{key: "DB", object: "shop-db"}]}, {name: "shop-db-2", keys: [{key: "DB", object: "shop-db"}]}]
	}
	expect: {
		message: "Provider aws, 1 object; mount it with secrets-store/v1alpha1/volume, source existing, class shop-db; the driver writes Secrets shop-db, shop-db-2 while a pod mounts it"
		details: {provider: "aws", class: "shop-db", objects: "shop-db", secrets: "shop-db,shop-db-2"} @exact()
	}
}
