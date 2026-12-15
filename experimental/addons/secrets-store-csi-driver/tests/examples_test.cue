// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_volumeShop: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: storefront
	      type: webservice
	      properties:
	        image: busybox:1.37
	        cmd: ["sleep", "infinity"]
	      traits:
	        - type: secrets-store/v1alpha1/volume
	          properties:
	            source:
	              openbao:
	                objects:
	                  - name: password
	                    key: db
	                    field: password
	"""#)

_volumeAzure: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: checkout
	  namespace: shop
	spec:
	  components:
	    - name: checkout
	      type: webservice
	      properties:
	        image: busybox:1.37
	        cmd: ["sleep", "infinity"]
	      traits:
	        - type: secrets-store/v1alpha1/volume
	          properties:
	            source:
	              azure:
	                vaultName: shop-kv
	                tenantId: 00000000-0000-0000-0000-000000000001
	                clientId: 00000000-0000-0000-0000-000000000002
	                objects:
	                  - name: payments-api-key
	                  - name: checkout-tls
	                    type: cert
	                    alias: tls.crt
	"""#)

_volumeAws: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: reports
	  namespace: shop
	spec:
	  components:
	    - name: nightly
	      type: cron-task
	      properties:
	        image: busybox:1.37
	        schedule: "0 2 * * *"
	        cmd: ["sh", "-c", "test -s /mnt/secrets-store/db.json"]
	        env:
	          - name: DB_URL
	            valueFrom:
	              secretKeyRef:
	                name: reports-db
	                key: url
	      traits:
	        - type: secrets-store/v1alpha1/volume
	          properties:
	            source:
	              aws:
	                region: eu-west-1
	                objects:
	                  - name: shop/reports/db
	                    alias: db.json
	            secrets:
	              - name: reports-db
	                keys:
	                  - key: url
	                    object: db.json
	"""#)

_classShared: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-shared
	  namespace: shop
	spec:
	  components:
	    - name: shop-db
	      type: secrets-store/v1alpha1/class
	      properties:
	        source:
	          openbao:
	            objects:
	              - name: username
	                key: db
	                field: username
	              - name: password
	                key: db
	                field: password
	    - name: orders
	      type: webservice
	      properties:
	        image: busybox:1.37
	        cmd: ["sleep", "infinity"]
	      traits:
	        - type: secrets-store/v1alpha1/volume
	          properties:
	            source:
	              existing:
	                class: shop-db
	"""#)

_trait: {
	_page:      _
	_c:         _page.spec.components[0]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: _page.metadata.namespace}
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: _c.name
		spec: template: spec: containers: [{name: _c.name, image: _c.properties.image}]
	}
	parameter: *_c.traits[0].properties | _
}

"the page's storefront mounts the db password from its namespace's folder": test.#TraitRender & _trait & {
	_page: _volumeShop
	expect: {
		outputs: "secret-provider-class": spec: {
			provider: "openbao"
			parameters: {roleName: "apps", objects: "- objectName: password\n  secretKey: password\n  secretPath: secret/data/apps/shop/db\n"} @exact()
		}
		output: spec: template: spec: containers: [{name: "storefront", volumeMounts: [{name: "secrets-store", mountPath: "/mnt/secrets-store", readOnly: true}]}]
	}
}

"the page's checkout reads a secret and a certificate from Azure Key Vault with workload identity": test.#TraitRender & _trait & {
	_page: _volumeAzure
	expect: outputs: "secret-provider-class": spec: {
		provider: "azure"
		parameters: {
			keyvaultName:   "shop-kv"
			tenantId:       "00000000-0000-0000-0000-000000000001"
			clientID:       "00000000-0000-0000-0000-000000000002"
			usePodIdentity: "false"
			objects:        "array:\n  - |\n    objectName: payments-api-key\n    objectType: secret\n  - |\n    objectAlias: tls.crt\n    objectName: checkout-tls\n    objectType: cert\n"
		} @exact()
	}
}

"the page's nightly report mounts its Secrets Manager secret into the CronJob and has it written to a Secret": test.#TraitRender & {
	_c:         _volumeAws.spec.components[0]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: "shop"}
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "nightly", spec: jobTemplate: spec: template: spec: containers: [{name: "nightly", image: "busybox:1.37"}]}
	parameter: _c.traits[0].properties
	expect: {
		outputs: "secret-provider-class": spec: {
			provider: "aws"
			parameters: {region: "eu-west-1", objects: "- objectAlias: db.json\n  objectName: shop/reports/db\n  objectType: secretsmanager\n"} @exact()
			secretObjects: [{secretName: "reports-db", type: "Opaque", data: [{key: "url", objectName: "db.json"}]}] @exact()
		}
		output: spec: jobTemplate: spec: template: spec: volumes: [{name: "secrets-store", csi: volumeAttributes: secretProviderClass: "nightly-secrets"}]
	}
}

"the page's shared class holds the shop db's username and password": test.#ComponentRender & {
	_c:         _classShared.spec.components[0]
	definition: _c.type
	context: {name: _c.name, namespace: "shop"}
	parameter: _c.properties
	expect: output: {
		kind: "SecretProviderClass"
		metadata: name: "shop-db"
		spec: parameters: objects: "- objectName: username\n  secretKey: username\n  secretPath: secret/data/apps/shop/db\n- objectName: password\n  secretKey: password\n  secretPath: secret/data/apps/shop/db\n"
	}
}

"the page's orders service mounts the shared class by name": test.#TraitRender & {
	_c:         _classShared.spec.components[1]
	definition: _c.traits[0].type
	context: {name: _c.name, namespace: "shop"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", spec: template: spec: containers: [{name: "orders", image: "busybox:1.37"}]}
	parameter: _c.traits[0].properties
	expect: {
		outputs: "secret-provider-class"?: _|_
		output: spec: template: spec: volumes: [{name: "secrets-store", csi: volumeAttributes: secretProviderClass: "shop-db"}]
	}
}
