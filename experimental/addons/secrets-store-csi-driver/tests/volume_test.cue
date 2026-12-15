import "vela/test"

_base: {
	definition: "secrets-store/v1alpha1/volume"
	context: {name: "storefront", namespace: "shop"}
}

_deploy: _base & {
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "storefront"
		spec: template: spec: {
			initContainers: [{name: "migrate", image: "shop-migrate"}]
			containers: [{name: "storefront", image: "shop"}, {name: "proxy", image: "envoy"}]
		}
	}
}

_openbao: source: openbao: objects: [{name: "password", key: "db", field: "password"}]

_csi: {
	name: "secrets-store"
	csi: {
		driver:   "secrets-store.csi.k8s.io"
		readOnly: true
		volumeAttributes: {secretProviderClass: "storefront-secrets"} @exact()
	} @exact()
}
_mount: {name: "secrets-store", mountPath: "/mnt/secrets-store", readOnly: true}

// --- the class each source renders ---

"openbao: a class reading the key from the namespace's own folder, as role apps": test.#TraitRender & _deploy & {
	parameter: _openbao
	expect: outputs: "secret-provider-class": {
		apiVersion: "secrets-store.csi.x-k8s.io/v1"
		kind:       "SecretProviderClass"
		metadata: name: "storefront-secrets"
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
			secretObjects?: _|_
		} @exact()
	}
}

"openbao: path reads any path, field left out takes the whole secret, and role, authPath and address are passed on": test.#TraitRender & _deploy & {
	parameter: source: openbao: {
		role:     "payments"
		authPath: "k8s-eu"
		address:  "https://bao.example.com:8200"
		objects: [{name: "stripe.json", path: "kv/data/payments/stripe"}]
	}
	expect: outputs: "secret-provider-class": spec: parameters: {
		roleName:             "payments"
		openbaoAuthMountPath: "k8s-eu"
		openbaoAddress:       "https://bao.example.com:8200"
		objects: """
			- objectName: stripe.json
			  secretPath: kv/data/payments/stripe

			"""
	} @exact()
}

"azure: workload identity with the client ID, and each object as the provider's nested list": test.#TraitRender & _deploy & {
	parameter: source: azure: {
		vaultName: "shop-kv"
		tenantId:  "00000000-0000-0000-0000-000000000001"
		clientId:  "00000000-0000-0000-0000-000000000002"
		objects: [{name: "db-password"}, {name: "tls", type: "cert", alias: "tls.pem", version: "abc123"}]
	}
	expect: outputs: "secret-provider-class": spec: {
		provider: "azure"
		parameters: {
			keyvaultName:   "shop-kv"
			tenantId:       "00000000-0000-0000-0000-000000000001"
			clientID:       "00000000-0000-0000-0000-000000000002"
			usePodIdentity: "false"
			objects: """
				array:
				  - |
				    objectName: db-password
				    objectType: secret
				  - |
				    objectAlias: tls.pem
				    objectName: tls
				    objectType: cert
				    objectVersion: abc123

				"""
		} @exact()
	}
}

"azure: a VM's managed identity, the user-assigned one when clientId names it": test.#TraitRender & _deploy & {
	parameter: source: azure: {
		vaultName: "shop-kv"
		tenantId:  "00000000-0000-0000-0000-000000000001"
		identity:  "vm"
		clientId:  "00000000-0000-0000-0000-000000000003"
		objects: [{name: "db-password"}]
	}
	expect: outputs: "secret-provider-class": spec: parameters: {
		keyvaultName:           "shop-kv"
		tenantId:               "00000000-0000-0000-0000-000000000001"
		useVMManagedIdentity:   "true"
		userAssignedIdentityID: "00000000-0000-0000-0000-000000000003"
		usePodIdentity:         "false"
		objects:                string
	} @exact()
}

"azure: a VM's system-assigned identity when no clientId is given": test.#TraitRender & _deploy & {
	parameter: source: azure: {vaultName: "shop-kv", tenantId: "t", identity: "vm", objects: [{name: "db-password"}]}
	expect: outputs: "secret-provider-class": spec: parameters: {
		useVMManagedIdentity:    "true"
		userAssignedIdentityID?: _|_
		clientID?:               _|_
	}
}

"aws: Secrets Manager and Parameter Store objects, the region and Pod Identity": test.#TraitRender & _deploy & {
	parameter: source: aws: {
		region:      "eu-west-1"
		podIdentity: true
		objects: [{name: "shop/db", alias: "db.json"}, {name: "/shop/feature-flags", type: "ssmparameter", alias: "flags", version: "3"}]
	}
	expect: outputs: "secret-provider-class": spec: {
		provider: "aws"
		parameters: {
			region:         "eu-west-1"
			usePodIdentity: "true"
			objects: """
				- objectAlias: db.json
				  objectName: shop/db
				  objectType: secretsmanager
				- objectAlias: flags
				  objectName: /shop/feature-flags
				  objectType: ssmparameter
				  objectVersion: "3"

				"""
		} @exact()
	}
}

"aws: no region and IRSA by default": test.#TraitRender & _deploy & {
	parameter: source: aws: objects: [{name: "shop-db"}]
	expect: outputs: "secret-provider-class": spec: parameters: {
		objects: """
			- objectName: shop-db
			  objectType: secretsmanager

			"""
	} @exact()
}

"gcp: each secret version by resource name, to the file path given": test.#TraitRender & _deploy & {
	parameter: source: gcp: objects: [{name: "projects/shop/secrets/db/versions/latest", path: "db-password"}]
	expect: outputs: "secret-provider-class": spec: {
		provider: "gcp"
		parameters: {
			secrets: """
				- resourceName: projects/shop/secrets/db/versions/latest
				  path: db-password

				"""
		} @exact()
	}
}

"custom: any provider, its parameters as given": test.#TraitRender & _deploy & {
	parameter: source: custom: {provider: "akeyless", parameters: {akeylessGatewayURL: "https://gw.example.com", objects: "- secretPath: /shop/db\n  fileName: db\n"}}
	expect: outputs: "secret-provider-class": spec: {
		provider: "akeyless"
		parameters: {akeylessGatewayURL: "https://gw.example.com", objects: "- secretPath: /shop/db\n  fileName: db\n"} @exact()
	}
}

"existing: no class of its own, the volume naming the one given": test.#TraitRender & _deploy & {
	parameter: source: existing: class: "shop-shared"
	expect: {
		outputs: "secret-provider-class"?: _|_
		output: spec: template: spec: volumes: [{name: "secrets-store", csi: volumeAttributes: secretProviderClass: "shop-shared"}] @contains()
	}
}

// --- the pod template ---

"mounts the class read-only at /mnt/secrets-store in every container, init containers left alone": test.#TraitRender & _deploy & {
	parameter: _openbao
	expect: output: spec: template: spec: {
		volumes: [_csi] @contains()
		containers: [
			{name: "storefront", volumeMounts: [_mount] @exact()},
			{name: "proxy", volumeMounts: [_mount] @exact()},
		] @exact()
		initContainers: [{name: "migrate", volumeMounts?: _|_}]
	}
}

"containers names the ones that get it": test.#TraitRender & _deploy & {
	parameter: _openbao & {containers: ["storefront"]}
	expect: output: spec: template: spec: containers: [
		{name: "storefront", volumeMounts: [_mount]},
		{name: "proxy", volumeMounts?: _|_},
	]
}

"mountPath and volumeName move it": test.#TraitRender & _deploy & {
	parameter: _openbao & {mountPath: "/etc/shop/secrets/", volumeName: "shop-secrets"}
	expect: output: spec: template: spec: {
		volumes: [{name: "shop-secrets", csi: driver: "secrets-store.csi.k8s.io"}] @contains()
		containers: [{volumeMounts: [{name: "shop-secrets", mountPath: "/etc/shop/secrets", readOnly: true}]}, _]
	}
}

"nodePublishSecret names the Secret the provider reads its own credentials from": test.#TraitRender & _deploy & {
	parameter: source: {custom: {provider: "akeyless", parameters: akeylessGatewayURL: "https://gw.example.com"}}
	parameter: nodePublishSecret: "akeyless-creds"
	expect: output: spec: template: spec: volumes: [{name: "secrets-store", csi: nodePublishSecretRef: {name: "akeyless-creds"} @exact()}] @contains()
}

"a StatefulSet's pod template": test.#TraitRender & _base & {
	workload: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: name: "storefront", spec: template: spec: containers: [{name: "db", image: "pg"}]}
	parameter: _openbao
	expect: output: spec: template: spec: {volumes: [_csi], containers: [{name: "db", volumeMounts: [_mount]}]}
}

"a Job's pod template": test.#TraitRender & _base & {
	workload: {apiVersion: "batch/v1", kind: "Job", metadata: name: "storefront", spec: template: spec: containers: [{name: "task", image: "busybox"}]}
	parameter: _openbao
	expect: output: spec: template: spec: {volumes: [_csi], containers: [{name: "task", volumeMounts: [_mount]}]}
}

"a CronJob's pod template, through its job template": test.#TraitRender & _base & {
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "storefront", spec: {schedule: "@daily", jobTemplate: spec: template: spec: containers: [{name: "report", image: "busybox"}]}}
	parameter: _openbao
	expect: output: spec: {
		template?: _|_
		jobTemplate: spec: template: spec: {volumes: [_csi], containers: [{name: "report", volumeMounts: [_mount]}]}
	}
}

// --- Secrets the driver writes ---

"secrets has the driver write a Secret from the mounted objects": test.#TraitRender & _deploy & {
	parameter: _openbao & {secrets: [{name: "shop-db", keys: [{key: "DB_PASSWORD", object: "password"}]}]}
	expect: outputs: "secret-provider-class": spec: secretObjects: [{
		secretName: "shop-db"
		type:       "Opaque"
		data: [{key: "DB_PASSWORD", objectName: "password"}] @exact()
	}] @exact()
}

"secrets takes a Secret type and labels": test.#TraitRender & _deploy & {
	parameter: source: azure: {vaultName: "shop-kv", tenantId: "t", clientId: "c", objects: [{name: "tls", type: "cert", alias: "tls.crt"}, {name: "tls-key", type: "secret", alias: "tls.key"}]}
	parameter: secrets: [{name: "shop-tls", type: "kubernetes.io/tls", labels: team: "shop", keys: [{key: "tls.crt", object: "tls.crt"}, {key: "tls.key", object: "tls.key"}]}]
	expect: outputs: "secret-provider-class": spec: secretObjects: [{
		secretName: "shop-tls"
		type:       "kubernetes.io/tls"
		labels: team: "shop"
		data: [{key: "tls.crt", objectName: "tls.crt"}, {key: "tls.key", objectName: "tls.key"}]
	}]
}

// --- refusals ---

"refuses a source with no objects": test.#TraitRender & _deploy & {
	parameter: source: openbao: objects: []
	expect: error: =~"source.openbao.objects is empty: name at least one secret to mount"
}

"refuses two objects with one file name": test.#TraitRender & _deploy & {
	parameter: source: aws: objects: [{name: "shop-db", alias: "db"}, {name: "shop-db-old", alias: "db"}]
	expect: error: =~"two objects would both be the file db: give each its own name or alias"
}

"refuses a file name holding a slash, naming the alias as the way round": test.#TraitRender & _deploy & {
	parameter: source: aws: objects: [{name: "shop/db"}]
	expect: error: =~"shop/db is not a file name: give it an alias with no slash"
}

"refuses a file name of dots": test.#TraitRender & _deploy & {
	parameter: source: gcp: objects: [{name: "projects/p/secrets/s/versions/1", path: ".."}]
	expect: error: =~"\\.\\. is not a file name"
}

"refuses mounting over the root": test.#TraitRender & _deploy & {
	parameter: _openbao & {mountPath: "/"}
	expect: error: =~"mountPath / would hide the container's whole filesystem"
}

"refuses an openbao object with both key and path": test.#TraitRender & _deploy & {
	parameter: source: openbao: objects: [{name: "password", key: "db", path: "secret/data/x"}]
	expect: error: =~"object password names both key and path: give one"
}

"refuses an openbao object with neither key nor path": test.#TraitRender & _deploy & {
	parameter: source: openbao: objects: [{name: "password"}]
	expect: error: =~"object password names no key or path: give one"
}

"refuses azure workload identity without a client ID": test.#TraitRender & _deploy & {
	parameter: source: azure: {vaultName: "shop-kv", tenantId: "t", objects: [{name: "db"}]}
	expect: error: =~"source.azure: workload identity needs clientId, the client ID of the managed identity or app registration the service account is federated with"
}

"refuses a custom parameter that would hold a credential, pointing at nodePublishSecret": test.#TraitRender & _deploy & {
	parameter: source: custom: {provider: "akeyless", parameters: {akeylessAccessID: "p-abc", clientSecret: "hunter2"}}
	expect: error: =~"source.custom.parameters.clientSecret looks like a credential, which would land in the Application: put it in a Secret and name it in nodePublishSecret"
}

"refuses a Secret key naming an object the class doesn't mount": test.#TraitRender & _deploy & {
	parameter: _openbao & {secrets: [{name: "shop-db", keys: [{key: "DB_PASSWORD", object: "passwd"}]}]}
	expect: error: =~"secrets: shop-db's key DB_PASSWORD reads passwd, which isn't one of the objects mounted: password"
}

"refuses secrets with an existing class, which holds its own": test.#TraitRender & _deploy & {
	parameter: {source: existing: class: "shop-shared", secrets: [{name: "shop-db", keys: [{key: "K", object: "o"}]}]}
	expect: error: =~"secrets go on the class itself with an existing class: set them where shop-shared is written"
}

"refuses a container the workload hasn't got": test.#TraitRender & _deploy & {
	parameter: _openbao & {containers: ["sidecar"]}
	expect: error: =~"containers names sidecar, which the workload hasn't got: it has storefront, proxy"
}

// --- status ---

"says what it mounts from where": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "storefront", namespace: "shop"}
	parameter: image: "shop"
	traits: [{definition: "secrets-store/v1alpha1/volume", parameter: source: openbao: objects: [{name: "password", key: "db", field: "password"}, {name: "username", key: "db", field: "username"}]}]
	expect: traits: "secrets-store-v1alpha1-volume": {
		healthy: true
		message: "Mounts 2 objects from openbao at /mnt/secrets-store"
		details: {provider: "openbao", class: "storefront-secrets", objects: "password,username", mountPath: "/mnt/secrets-store"} @exact()
	}
}

"says one object, and the Secrets it has the driver write": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "storefront", namespace: "shop"}
	parameter: image: "shop"
	traits: [{definition: "secrets-store/v1alpha1/volume", parameter: {
		source: aws: objects: [{name: "shop-db", alias: "db"}]
		mountPath: "/etc/secrets/"
		secrets: [{name: "shop-db", keys: [{key: "DB", object: "db"}]}]
	}}]
	expect: traits: "secrets-store-v1alpha1-volume": {
		healthy: true
		message: "Mounts 1 object from aws at /etc/secrets; the driver writes Secret shop-db"
		details: {provider: "aws", class: "storefront-secrets", objects: "db", mountPath: "/etc/secrets", secrets: "shop-db"} @exact()
	}
}

"names the existing class it mounts": test.#ComponentStatus & {
	definition: "fixtures/deployment"
	context: {name: "storefront", namespace: "shop"}
	parameter: image: "shop"
	traits: [{definition: "secrets-store/v1alpha1/volume", parameter: source: existing: class: "shop-shared"}]
	expect: traits: "secrets-store-v1alpha1-volume": {
		healthy: true
		message: "Mounts the class shop-shared at /mnt/secrets-store"
		details: {class: "shop-shared", mountPath: "/mnt/secrets-store"} @exact()
	}
}
