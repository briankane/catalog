import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/yaml"
	"strings"
	"vela/test"
)

// Every example in the docs, word for word, and a case that renders or runs each.

_shopPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: mysql
	spec:
	  components:
	    - name: shop-db
	      type: mysql/v1alpha1/cluster
	      properties:
	        storage:
	          size: 20Gi
	        users:
	          - name: shop
	            databases:
	              - shop
	        backup:
	          s3:
	            bucket: shop-backups
	            credentials:
	              secret: shop-backup-s3
	          schedule: "0 2 * * *"
	    - name: api
	      type: webservice
	      dependsOn:
	        - shop-db
	      properties:
	        image: ghcr.io/acme/shop:1.4.0
	        env:
	          - name: DATABASE_URL
	            valueFrom:
	              secretKeyRef:
	                name: shop-db-shop
	                key: uri

	"""#)

_reportsPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: reports
	  namespace: mysql
	  annotations:
	    app.oam.dev/cel-expressions: "true"
	spec:
	  sources:
	    - name: db
	      type: mysql/v1alpha1/connection
	      properties:
	        name: shop-db
	  components:
	    - name: reports
	      type: webservice
	      properties:
	        image: ghcr.io/acme/reports:2.1.0
	        env:
	          - name: DB_HOST
	            value: "$(source.db.host)"
	          - name: DB_PORT
	            value: "$(string(source.db.readPort))"
	          - name: DB_PASSWORD
	            valueFrom:
	              secretKeyRef:
	                name: "$(source.db.secret)"
	                key: password

	"""#)

_backupNowPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-backup-now
	  namespace: mysql
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: backup
	        type: mysql/v1alpha1/backup
	        properties:
	          cluster: shop-db

	"""#)

_restorePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-restore
	  namespace: mysql
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: restore
	        type: mysql/v1alpha1/restore
	        properties:
	          cluster: shop-db
	          from: shop-db-1a2b3c4d5e
	          confirm: shop-db

	"""#)

_movePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: userdb
	  namespace: mysql
	spec:
	  components:
	    - name: userdb
	      type: mysql/v1alpha1/cluster
	      properties:
	        storage:
	          size: 10Gi
	        configuration: |
	          log_bin_trust_function_creators=ON
	        users:
	          - name: app
	            databases:
	              - userdb

	"""#)

_ordersPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: mysql
	spec:
	  components:
	    - name: orders-db
	      type: mysql/v1alpha1/cluster
	      properties:
	        storage:
	          size: 50Gi
	          class: fast
	        resources:
	          requests:
	            cpu: "2"
	            memory: 8Gi
	          limits:
	            memory: 8Gi
	        users:
	          - name: orders
	            databases:
	              - orders
	          - name: reporting
	            databases:
	              - orders
	            grants:
	              - SELECT
	        shareWith:
	          - reports
	        backup:
	          s3:
	            bucket: orders-backups
	            endpoint: http://seaweedfs-s3.seaweedfs.svc:8333
	            credentials:
	              secret: orders-backup-s3
	          schedule: "0 */6 * * *"
	          keep: 28

	"""#)

_releasePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-release
	  namespace: mysql
	spec:
	  components:
	    - name: migrate
	      type: task
	      properties:
	        image: ghcr.io/acme/shop-migrations:1.5.0
	  workflow:
	    steps:
	      - name: backup
	        type: mysql/v1alpha1/backup
	        properties:
	          cluster: shop-db
	      - name: migrate
	        type: apply-component
	        properties:
	          component: migrate

	"""#)

_restorePagePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-restore
	  namespace: mysql
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: restore
	        type: mysql/v1alpha1/restore
	        properties:
	          cluster: shop-db
	          from: cron-shop-db-main-20261222020000-1a2b3
	          confirm: shop-db

	"""#)

_cataloguePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: catalogue
	  namespace: mysql
	  annotations:
	    app.oam.dev/cel-expressions: "true"
	spec:
	  sources:
	    - name: db
	      type: mysql/v1alpha1/connection
	      properties:
	        name: shop-db
	  components:
	    - name: catalogue
	      type: webservice
	      properties:
	        image: ghcr.io/acme/catalogue:1.0.0
	        env:
	          - name: DB_HOST
	            value: "$(source.db.host)"
	          - name: DB_READ_PORT
	            value: "$(string(source.db.readPort))"
	          - name: DB_USER
	            value: "$(source.db.user)"
	          - name: DB_PASSWORD
	            valueFrom:
	              secretKeyRef:
	                name: "$(source.db.secret)"
	                key: password

	"""#)

// What a step names the object it makes for shop-db.
_name: "shop-db-\(strings.SliceRunes(hex.Encode(sha256.Sum256("mysql/shop-db/test-step-id")), 0, 10))"

// _comp renders a page's component i as an Application in the page's namespace would.
_comp: {
	_page: _
	_i:    *0 | int
	_c:    _page.spec.components[_i]
	definition: _c.type
	context: {name: _c.name, appName: _page.metadata.name, namespace: _page.metadata.namespace, appNamespace: _page.metadata.namespace}
	if _c.properties != _|_ {parameter: _c.properties}
}

// _step runs a page's workflow step i.
_step: {
	_page: _
	_i:    *0 | int
	_s:    _page.spec.workflow.steps[_i]
	definition: _s.type
	crds: ["crds/mysql.yaml"]
	context: namespace: _page.metadata.namespace
	parameter: _s.properties
}

"the guide's shop: a user whose uri the app reads, nightly backups": test.#ComponentRender & _comp & {
	_page: _shopPage
	expect: output: spec: {
		mysql: volumeSpec: persistentVolumeClaim: resources: requests: storage: "20Gi"
		users: [{name: "shop", dbs: ["shop"], passwordSecretRef: name: _shopPage.spec.components[1].properties.env[0].valueFrom.secretKeyRef.name}]
		backup: schedule: [{schedule: "0 2 * * *", keep: 7}]
	}
}

"the guide's reports reads shop-db through the source, and names its user's Secret": test.#SourceExec & {
	let S = _reportsPage.spec.sources[0]
	definition: S.type
	crds: ["crds/mysql.yaml"]
	context: {name: _reportsPage.metadata.name, namespace: _reportsPage.metadata.namespace}
	parameter: S.properties
	resources: [{apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQL", metadata: {name: "shop-db", namespace: "mysql"}, spec: {mysql: size: 3, users: [{name: "shop", passwordSecretRef: name: "shop-db-shop"}]}}]
	expect: output: {host: "shop-db-haproxy.mysql.svc", readPort: 3307, secret: "shop-db-shop"}
}

"the guide's backup now": test.#WorkflowStepExec & _step & {
	_page: _backupNowPage
	expect: {phase: "running", resources: [{apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQLBackup", metadata: {name: _name, namespace: "mysql"}, spec: clusterName: "shop-db"}]}
}

_db: {apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQL", metadata: {name: "shop-db", namespace: "mysql"}, spec: backup: storages: main: {type: "s3", s3: bucket: "shop-backups"}}

"the guide's restore, confirmed by name": test.#WorkflowStepExec & _step & {
	_page: _restorePage
	resources: [_db]
	expect: {phase: "running", resources: [{apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQLRestore", metadata: {name: _name, namespace: "mysql"}, spec: backupName: "shop-db-1a2b3c4d5e"}]}
}

"the move's new cluster": test.#ComponentRender & _comp & {
	_page: _movePage
	expect: output: {metadata: name: "userdb", spec: {mysql: configuration: =~"\nlog_bin_trust_function_creators=ON\n$", users: [{name: "app", dbs: ["userdb"], passwordSecretRef: name: "userdb-app"}]}}
}

"the cluster page's orders: a class of its own, a read-only user, shared, backed up every six hours": test.#ComponentRender & _comp & {
	_page: _ordersPage
	expect: {
		output: spec: {
			mysql: {resources: {requests: {cpu: "2", memory: "8Gi"}, limits: memory: "8Gi"}, volumeSpec: persistentVolumeClaim: storageClassName: "fast"}
			users: [{name: "orders", grants: ["ALL"]}, {name: "reporting", grants: ["SELECT"]}]
			backup: {storages: main: s3: endpointUrl: "http://seaweedfs-s3.seaweedfs.svc:8333", schedule: [{schedule: "0 */6 * * *", keep: 28}]}
		}
		outputs: "network-policy-proxy": spec: ingress: [{from: [_, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "reports"}]}, _]
	}
}

"the backup page's release backs shop-db up ahead of its migration": test.#WorkflowStepExec & _step & {
	_page: _releasePage
	expect: {phase: "running", resources: [{apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQLBackup", metadata: {name: _name, namespace: "mysql"}}]}
}

"the restore page's scheduled backup": test.#WorkflowStepExec & _step & {
	_page: _restorePagePage
	resources: [_db]
	expect: {phase: "running", resources: [{apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQLRestore", metadata: {name: _name, namespace: "mysql"}, spec: backupName: "cron-shop-db-main-20261222020000-1a2b3"}]}
}

"the connection page's catalogue": test.#SourceExec & {
	let S = _cataloguePage.spec.sources[0]
	definition: S.type
	crds: ["crds/mysql.yaml"]
	context: {name: _cataloguePage.metadata.name, namespace: _cataloguePage.metadata.namespace}
	parameter: S.properties
	resources: [_db]
	expect: output: host: "shop-db-haproxy.mysql.svc"
}
