// Each case renders, or runs, the YAML its docs page shows, character for character: change the two together. The
// file sorts with the step tests, ahead of the rest.

import (
	"encoding/yaml"
	"vela/test"
)

_backupPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders-release
	  namespace: default
	spec:
	  components:
	    - name: migrate
	      type: task
	      properties:
	        image: ghcr.io/example/orders-migrate:2.4.0
	  workflow:
	    steps:
	      - name: backup
	        type: cloudnative-pg/v1alpha1/backup
	        properties:
	          cluster: orders-db
	      - name: migrate
	        type: apply-component
	        properties:
	          component: migrate
	"""#)

_clusterPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: default
	spec:
	  components:
	    - name: backups
	      type: barman-cloud/v1alpha1/object-store
	      properties:
	        destinationPath: s3://backups/postgres
	        credentials:
	          s3:
	            secret: backup-s3
	    - name: orders-db
	      type: cloudnative-pg/v1alpha1/cluster
	      dependsOn: [backups]
	      properties:
	        instances: 3
	        postgresVersion: 17
	        storage:
	          size: 20Gi
	        bootstrap:
	          initdb:
	            database: orders
	            owner: orders
	        backup:
	          objectStore: backups
	      traits:
	        - type: cloudnative-pg/v1alpha1/scheduled-backup
	          properties:
	            schedule: 0 2 * * *
	"""#)

_clusterRolesPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: default
	spec:
	  components:
	    - name: orders-db
	      type: cloudnative-pg/v1alpha1/cluster
	      properties:
	        postInitSQL:
	          - CREATE ROLE orders_owner NOLOGIN
	          - CREATE ROLE orders_rw NOLOGIN
	          - CREATE SCHEMA orders AUTHORIZATION orders_owner
	          - GRANT USAGE ON SCHEMA orders TO orders_rw
	          - ALTER DEFAULT PRIVILEGES FOR ROLE orders_owner IN SCHEMA orders GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO orders_rw
	        roles:
	          - name: orders_owner_user
	            inherit: false
	            inRoles: [orders_owner]
	          - name: orders_rw_user
	            inherit: false
	            inRoles: [orders_rw]
	"""#)
_connectionPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: reports
	  namespace: default
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: db
	      type: cloudnative-pg/v1alpha1/connection
	      properties:
	        name: orders-db
	  components:
	    - name: reports
	      type: webservice
	      properties:
	        image: ghcr.io/example/reports:1.0.0
	        env:
	          - name: PGHOST
	            value: '$(source.db.readHost)'
	          - name: PGDATABASE
	            value: '$(source.db.database)'
	          - name: PGPASSWORD
	            valueFrom:
	              secretKeyRef:
	                name: '$(source.db.secret)'
	                key: password
	"""#)

_databasePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: default
	spec:
	  components:
	    - name: orders
	      type: cloudnative-pg/v1alpha1/database
	      properties:
	        cluster: shop-db
	        owner:
	          rotate: 720h
	        extensions:
	          - name: pg_trgm
	    - name: orders-api
	      type: webservice
	      dependsOn: [orders]
	      properties:
	        image: ghcr.io/example/orders-api:1.0.0
	        env:
	          - name: PGHOST
	            value: shop-db-rw
	          - name: PGDATABASE
	            value: orders
	          - name: PGUSER
	            valueFrom:
	              secretKeyRef:
	                name: orders-owner-password
	                key: username
	          - name: PGPASSWORD
	            valueFrom:
	              secretKeyRef:
	                name: orders-owner-password
	                key: password
	"""#)

_guideAppPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: catalog
	  namespace: default
	spec:
	  components:
	    - name: catalog
	      type: cloudnative-pg/v1alpha1/database
	      properties:
	        cluster: shop-db
	    - name: catalog-api
	      type: webservice
	      dependsOn: [catalog]
	      properties:
	        image: postgres:18
	        cmd: [sh, -c, 'while true; do psql -c "select now()"; sleep 30; done']
	        env:
	          - name: PGHOST
	            value: shop-db-pooler-rw
	          - name: PGDATABASE
	            value: catalog
	          - name: PGUSER
	            valueFrom:
	              secretKeyRef:
	                name: catalog-owner-password
	                key: username
	          - name: PGPASSWORD
	            valueFrom:
	              secretKeyRef:
	                name: catalog-owner-password
	                key: password
	"""#)

_guideClusterPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-db
	  namespace: default
	spec:
	  components:
	    - name: shop-db
	      type: cloudnative-pg/v1alpha1/cluster
	      properties:
	        instances: 2
	        storage:
	          size: 20Gi
	      traits:
	        - type: cloudnative-pg/v1alpha1/pooler
	"""#)

_object_storePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: backups
	  namespace: default
	spec:
	  components:
	    - name: backups
	      type: barman-cloud/v1alpha1/object-store
	      properties:
	        destinationPath: s3://postgres/
	        endpointURL: http://minio.minio.svc:9000
	        credentials:
	          s3:
	            secret: minio-backup
	            accessKeyId: rootUser
	            secretAccessKey: rootPassword
	        retention: 14d
	        compression: gzip
	"""#)

_poolerPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-db
	  namespace: default
	spec:
	  components:
	    - name: shop-db
	      type: cloudnative-pg/v1alpha1/cluster
	      properties:
	        instances: 2
	      traits:
	        - type: cloudnative-pg/v1alpha1/pooler
	          properties:
	            instances: 2
	            poolMode: transaction
	            parameters:
	              max_client_conn: "500"
	"""#)

_scheduled_backupPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: billing-db
	  namespace: default
	spec:
	  components:
	    - name: billing-db
	      type: cloudnative-pg/v1alpha1/cluster
	      properties:
	        backup:
	          objectStore: backups
	      traits:
	        - type: cloudnative-pg/v1alpha1/scheduled-backup
	          properties:
	            schedule: 30 1 * * *
	            immediate: true
	"""#)
_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: _c.type
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	parameter: *_c.properties | {}
}
_trait: {
	_page:      _
	_ci:        *0 | int
	_i:         *0 | int
	_c:         _page.spec.components[_ci]
	_t:         _c.traits[_i]
	definition: _t.type
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	workload: {apiVersion: "postgresql.cnpg.io/v1", kind: "Cluster", metadata: name: _c.name}
	parameter: *_t.properties | {}
}

"the guide's shared cluster runs two instances from the catalog": test.#ComponentRender & _comp & {
	_page: _guideClusterPage
	expect: output: spec: {instances: 2, storage: size: "20Gi", enablePDB: true, imageCatalogRef: major: 18}
}

"the guide's cluster has PgBouncer in front": test.#TraitRender & _trait & {
	_page: _guideClusterPage
	expect: outputs: pooler: {metadata: name: "shop-db-pooler-rw", spec: {cluster: name: "shop-db", pgbouncer: poolMode: "session"}}
}

"the guide's database goes in the shared cluster, named for the component": test.#ComponentRender & _comp & {
	_page: _guideAppPage
	expect: {
		output: spec: {cluster: name: "shop-db", name: "catalog", owner: "catalog"}
		outputs: owner: metadata: name: "catalog-owner"
	}
}

"the cluster page's cluster archives to its store": test.#ComponentRender & _comp & {
	_page: _clusterPage
	_i:    1
	expect: output: spec: {
		instances: 3
		imageCatalogRef: major: 17
		bootstrap: initdb: {database: "orders", owner: "orders"}
		plugins: [{parameters: barmanObjectName: "backups"}]
	}
}

"the cluster page's store reads its keys from a Secret": test.#ComponentRender & _comp & {
	_page: _clusterPage
	expect: output: spec: configuration: {
		destinationPath: "s3://backups/postgres"
		s3Credentials: accessKeyId: {name: "backup-s3", key: "ACCESS_KEY_ID"}
	}
}

"the cluster page's backup runs at 02:00": test.#TraitRender & _trait & {
	_page: _clusterPage
	_ci:   1
	expect: outputs: backup: spec: schedule: "0 0 2 * * *"
}

"the database page's owner rotates every 30 days": test.#ComponentRender & _comp & {
	_page: _databasePage
	expect: {
		output: spec: {name: "orders", extensions: [{name: "pg_trgm"}]}
		outputs: owner: spec: password: duration: "720h"
	}
}

"the pooler page's pooler shares by transaction": test.#TraitRender & _trait & {
	_page: _poolerPage
	expect: outputs: pooler: spec: {instances: 2, pgbouncer: {poolMode: "transaction", parameters: max_client_conn: "500"}}
}

"the scheduled-backup page's backup runs at 01:30, and once now": test.#TraitRender & _trait & {
	_page: _scheduled_backupPage
	expect: outputs: backup: spec: {schedule: "0 30 1 * * *", immediate: true}
}

"the object-store page's store is on MinIO": test.#ComponentRender & _comp & {
	_page: _object_storePage
	expect: output: spec: {
		retentionPolicy: "14d"
		configuration: {
			endpointURL: "http://minio.minio.svc:9000"
			s3Credentials: secretAccessKey: {name: "minio-backup", key: "rootPassword"}
			wal: compression: "gzip"
		}
	}
}
"the backup page's step backs orders-db up": test.#WorkflowStepExec & {
	_s:         _backupPage.spec.workflow.steps[0]
	definition: _s.type
	crds: ["crds/backups.yaml"]
	context: {namespace: _backupPage.metadata.namespace, appName: _backupPage.metadata.name}
	parameter: _s.properties
	expect: resources: [{apiVersion: "postgresql.cnpg.io/v1", kind: "Backup", metadata: name: "orders-db-test-step-id", spec: cluster: name: "orders-db"}]
}

"the connection page's source reads orders-db": test.#SourceExec & {
	_s:         _connectionPage.spec.sources[0]
	definition: _s.type
	crds: ["crds/clusters.yaml"]
	context: {name: _s.name, namespace: _connectionPage.metadata.namespace}
	parameter: _s.properties
	resources: [{apiVersion: "postgresql.cnpg.io/v1", kind: "Cluster", metadata: {name: "orders-db", namespace: "default"}, spec: {instances: 1, storage: size: "1Gi"}}]
	expect: output: {readHost: "orders-db-ro.default.svc", database: "app", secret: "orders-db-app"}
}

"the cluster page's roles: a schema made once, and a user of its own for each role": test.#ComponentRender & _comp & {
	_page: _clusterRolesPage
	expect: {
		output: spec: {
			bootstrap: initdb: postInitApplicationSQL: [_, _, _, _, _, _, "CREATE SCHEMA orders AUTHORIZATION orders_owner", _, _]
			managed: roles: [
				{name: "orders_owner_user", inherit: false, inRoles: ["orders_owner"], passwordSecret: name: "orders-db-orders-owner-user"},
				{name: "orders_rw_user", inherit: false, inRoles: ["orders_rw"], passwordSecret: name: "orders-db-orders-rw-user"},
			]
		}
		outputs: "roles-role": rules: [_, {resourceNames: ["orders-db-orders-owner-user", "orders-db-orders-rw-user"]}]
	}
}
