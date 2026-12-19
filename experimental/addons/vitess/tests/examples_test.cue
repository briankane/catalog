// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/yaml"
	"strings"
	"vela/test"
)

_clusterPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: vitess
	spec:
	  components:
	    - name: orders
	      type: vitess/v1alpha1/cluster
	      properties:
	        version: "24"
	        users:
	          secret: orders-users
	        keyspaces:
	          - name: commerce
	          - name: customer
	            shards: 2
	            storage:
	              size: 20Gi

	"""#)

_keyspacePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: vitess
	spec:
	  components:
	    - name: orders
	      type: vitess/v1alpha1/cluster
	      properties:
	        version: "24"
	        users:
	          secret: orders-users
	        keyspaces:
	          - name: commerce
	      traits:
	        - type: vitess/v1alpha1/keyspace
	          properties:
	            name: customer
	            shards: 2

	"""#)

_schemaPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: vitess
	spec:
	  components:
	    - name: orders
	      type: vitess/v1alpha1/cluster
	      properties:
	        version: "24"
	        users:
	          secret: orders-users
	        keyspaces:
	          - name: commerce
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	      - name: schema
	        type: vitess/v1alpha1/schema
	        properties:
	          cluster: orders
	          keyspace: commerce
	          sql: |
	            CREATE TABLE IF NOT EXISTS product (sku VARBINARY(128), description VARBINARY(128), price BIGINT, PRIMARY KEY (sku));
	            CREATE TABLE IF NOT EXISTS customer (customer_id BIGINT NOT NULL AUTO_INCREMENT, email VARBINARY(128), PRIMARY KEY (customer_id));
	          vschema:
	            tables:
	              product: {}
	              customer: {}

	"""#)

_vreplicationPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: vitess
	spec:
	  components:
	    - name: orders
	      type: vitess/v1alpha1/cluster
	      properties:
	        version: "24"
	        users:
	          secret: orders-users
	        keyspaces:
	          - name: commerce
	          - name: customer
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	      - name: copy
	        type: vitess/v1alpha1/vreplication
	        properties:
	          cluster: orders
	          type: move-tables
	          workflow: commerce2customer
	          keyspace: customer
	          action: create
	          source: commerce
	          tables: [customer, corder]
	      - name: approve
	        type: suspend
	      - name: switch
	        type: vitess/v1alpha1/vreplication
	        properties:
	          cluster: orders
	          type: move-tables
	          workflow: commerce2customer
	          keyspace: customer
	          action: switch-traffic
	      - name: complete
	        type: vitess/v1alpha1/vreplication
	        properties:
	          cluster: orders
	          type: move-tables
	          workflow: commerce2customer
	          keyspace: customer
	          action: complete

	"""#)

_backupPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: vitess
	spec:
	  components:
	    - name: orders
	      type: vitess/v1alpha1/cluster
	      properties:
	        version: "24"
	        users:
	          secret: orders-users
	        keyspaces:
	          - name: commerce
	        backup:
	          location:
	            s3:
	              bucket: vitess-backups
	              endpoint: http://seaweedfs-s3.storage.svc:8333
	              pathStyle: true
	              credentials:
	                secret: orders-s3
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	      - name: backup
	        type: vitess/v1alpha1/backup
	        properties:
	          cluster: orders
	          keyspace: commerce

	"""#)

_connectionPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: vitess
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: db
	      type: vitess/v1alpha1/connection
	      properties:
	        name: orders
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop:1.0.0
	        env:
	          - name: MYSQL_HOST
	            value: '$(source.db.host)'
	          - name: MYSQL_DATABASE
	            value: commerce
	          - name: MYSQL_PASSWORD
	            valueFrom:
	              secretKeyRef:
	                name: shop-mysql
	                key: password

	"""#)
_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: _c.type
	context: {name: _c.name, appName: _page.metadata.name, namespace: _page.metadata.namespace, appNamespace: _page.metadata.namespace}
	parameter: _c.properties
}

// The page's cluster as the operator reports it, for its steps.
_live: {
	_page: _
	_c:    _page.spec.components[0]
	out: {
		apiVersion: "planetscale.com/v2"
		kind:       "VitessCluster"
		metadata: {name: _c.name, namespace: _page.metadata.namespace}
		spec: {
			images: vtctld: "vitess/lite:v24.0.6"
			if _c.properties.backup != _|_ {backup: _c.properties.backup}
			cells: [{name: "zone1", gateway: authentication: static: secret: name: _c.properties.users.secret}]
			keyspaces: [for k in _c.properties.keyspaces {name: k.name}]
		}
		status: {
			vitessDashboard: serviceName: "\(_c.name)-vtctld-2a6c4ef0"
			cells: zone1: gatewayAvailable: "True"
		}
	}
}

// A step's Job, named for the cluster and a hash of the step's session.
_job: {
	verb: string
	out:  "orders-\(verb)-\(strings.SliceRunes(hex.Encode(sha256.Sum256("vitess/orders/test-step-id")), 0, 10))"
}

_stepOf: {
	_page:      _
	_i:         int
	_s:         _page.spec.workflow.steps[_i]
	definition: _s.type
	crds: ["crds/vitess.yaml"]
	context: namespace: _page.metadata.namespace
	parameter: _s.properties
	let P = _page
	resources: [(_live & {_page: P}).out, ...]
}

"the cluster page's cluster: two keyspaces, the second in two shards of 20Gi": test.#ComponentRender & _comp & {
	_page: _clusterPage
	expect: output: spec: {
		keyspaces: [{name: "commerce", partitionings: [{equal: parts: 1}]}, {name: "customer", partitionings: [{equal: {parts: 2, shardTemplate: tabletPools: [{dataVolumeClaimTemplate: resources: requests: storage: "20Gi"}]}}]}] @exact()
	}
}

"the keyspace page's trait adds customer beside commerce": test.#ComponentRender & _comp & {
	_page: _keyspacePage
	traits: [{definition: _keyspacePage.spec.components[0].traits[0].type, parameter: _keyspacePage.spec.components[0].traits[0].properties}]
	expect: output: spec: {
		keyspaces: [{name: "commerce"}, {name: "customer", partitionings: [{equal: parts: 2}]}] @exact()
	}
}

"the schema page's cluster renders": test.#ComponentRender & _comp & {
	_page: _schemaPage
	expect: output: kind: "VitessCluster"
}

"the schema page's step creates two tables and their VSchema": test.#WorkflowStepExec & _stepOf & {
	_page: _schemaPage
	_i:    1
	expect: {
		phase: "running"
		resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: (_job & {verb: "schema"}).out, spec: template: spec: containers: [{env: [
			_, {value: "commerce"}, {value: "vitess"}, {name: "SQL", value: =~"^CREATE TABLE IF NOT EXISTS product"},
			{name: "VSCHEMA", value: "{\"tables\":{\"customer\":{},\"product\":{}}}"},
		] @exact()
		}]}]
	}
}

"the vreplication page's cluster renders": test.#ComponentRender & _comp & {
	_page: _vreplicationPage
	expect: output: spec: keyspaces: [{name: "commerce"}, {name: "customer"}]
}

"the vreplication page's copy moves two tables": test.#WorkflowStepExec & _stepOf & {
	_page: _vreplicationPage
	_i:    1
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: (_job & {verb: "vrepl"}).out, spec: template: spec: containers: [{env: [_, _, _, _, {value: "create"}, _, {value: "--source-keyspace=commerce --tables=customer,corder"}]}]}]
}

"the vreplication page's switch switches traffic": test.#WorkflowStepExec & _stepOf & {
	_page: _vreplicationPage
	_i:    3
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: (_job & {verb: "vrepl"}).out, spec: template: spec: containers: [{env: [_, _, _, _, {value: "switch-traffic"}, _, _]}]}]
}

"the vreplication page's complete completes the workflow": test.#WorkflowStepExec & _stepOf & {
	_page: _vreplicationPage
	_i:    4
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: (_job & {verb: "vrepl"}).out, spec: template: spec: containers: [{env: [_, _, _, _, {value: "complete"}, _, _]}]}]
}

"the backup page's cluster backs up to SeaweedFS": test.#ComponentRender & _comp & {
	_page: _backupPage
	expect: output: spec: backup: locations: [{s3: {bucket: "vitess-backups", endpoint: "http://seaweedfs-s3.storage.svc:8333", forcePathStyle: true, authSecret: name: "orders-s3"}}]
}

"the backup page's step backs up commerce": test.#WorkflowStepExec & _stepOf & {
	_page: _backupPage
	_i:    1
	resources: [_, {apiVersion: "planetscale.com/v2", kind: "VitessShard", metadata: {name: "orders-commerce-x", namespace: "vitess", labels: {"planetscale.com/cluster": "orders", "planetscale.com/keyspace": "commerce"}}, spec: name: "-"}]
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: (_job & {verb: "backup"}).out, spec: template: spec: containers: [{env: [_, {name: "SHARDS", value: "commerce/-"}, _]}]}]
}

"the connection page's source reads orders": test.#SourceExec & {
	_s:         _connectionPage.spec.sources[0]
	definition: _s.type
	crds: ["crds/vitess.yaml"]
	context: {name: _s.name, namespace: _connectionPage.metadata.namespace}
	parameter: _s.properties
	resources: [(_live & {_page: _clusterPage}).out]
	expect: output: {host: "orders.vitess.svc", port: 3306, usersSecret: "orders-users"}
}
