// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/yaml"
	"strings"
	"vela/test"
)

_cachePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-cache
	  namespace: valkey
	spec:
	  components:
	    - name: cache
	      type: valkey/v1alpha1/cluster
	      properties:
	        config: |
	          maxmemory 256mb
	          maxmemory-policy allkeys-lru

	"""#)

_sessionsPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: sessions
	  namespace: valkey
	spec:
	  components:
	    - name: sessions
	      type: valkey/v1alpha1/cluster
	      properties:
	        mode: cluster
	        shards: 3
	        replicas: 1
	        persistence: aof
	        keepVolumes: true
	        storage:
	          size: 5Gi
	        auth:
	          secret: sessions-password
	        shareWith:
	          - shop

	"""#)

_userPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop-cache
	  namespace: valkey
	spec:
	  components:
	    - name: cache
	      type: valkey/v1alpha1/cluster
	    - name: catalog-reader
	      type: valkey/v1alpha1/user
	      properties:
	        cluster: cache
	        keys:
	          - "%R~catalog:*"
	        commands:
	          - "+@read"
	          - "-@dangerous"

	"""#)

_backupPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: sessions
	  namespace: valkey
	spec:
	  components:
	    - name: sessions
	      type: valkey/v1alpha1/cluster
	      properties:
	        persistence: rdb
	        keepVolumes: true
	      traits:
	        - type: valkey/v1alpha1/scheduled-backup
	          properties:
	            schedule: "0 3 * * *"
	            bucket: valkey-backups
	            endpoint: seaweedfs-s3.seaweedfs:8333
	            insecure: true
	            credentials:
	              secret: backup-keys
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	      - name: backup-now
	        type: valkey/v1alpha1/backup
	        properties:
	          cluster: sessions
	          bucket: valkey-backups
	          endpoint: seaweedfs-s3.seaweedfs:8333
	          insecure: true
	          credentials:
	            secret: backup-keys

	"""#)

_restorePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: sessions-restored
	  namespace: valkey
	spec:
	  components:
	    - name: sessions-restored
	      type: valkey/v1alpha1/cluster
	      properties:
	        persistence: rdb
	        keepVolumes: true
	        restore:
	          backup: sessions-1a2b3c4d5e

	"""#)

_connectionPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	  annotations:
	    app.oam.dev/cel-expressions: "true"
	spec:
	  sources:
	    - name: cache
	      type: valkey/v1alpha1/connection
	      properties:
	        name: sessions
	        namespace: valkey
	  components:
	    - name: shop
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop:1.0.0
	        env:
	          - name: VALKEY_HOST
	            value: '$(source.cache.host)'
	          - name: VALKEY_MODE
	            value: '$(source.cache.mode)'
	          - name: VALKEY_PASSWORD
	            valueFrom:
	              secretKeyRef:
	                name: sessions-password
	                key: password

	"""#)
// _comp renders a page's component i as an Application in the page's namespace would.
_comp: {
	_page: _
	_i:    *0 | int
	_c:    _page.spec.components[_i]
	definition: _c.type
	context: {name: _c.name, appName: _page.metadata.name, namespace: _page.metadata.namespace, appNamespace: _page.metadata.namespace}
	if _c.properties != _|_ {parameter: _c.properties}
}

"the guide's cache: standalone, no volumes, a generated password, its config appended": test.#ComponentRender & _comp & {
	_page: _cachePage
	expect: output: spec: {
		standalone: true
		emptyDir: {}
		anonymousAuth: false
		servicePassword?: _|_
		extraConfig: "maxmemory 256mb\nmaxmemory-policy allkeys-lru\n"
	}
}

"the guide's sessions: 3 shards of AOF on 5Gi, kept on delete, failing over by hand, shared with shop": test.#ComponentRender & _comp & {
	_page: _sessionsPage
	expect: output: spec: {
		nodes:          3
		replicas:       1
		takeoverPolicy: "Manual"
		persistence: mode: "aof"
		storage: spec: resources: requests: storage: "5Gi"
		persistentVolumeClaimRetentionPolicy: whenDeleted: "Retain"
		servicePassword: {name: "sessions-password", key: "password"}
		networkPolicy: clients: [{podSelector: {}}, {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "shop"}] @exact()
	}
}

"the guide's user reads catalog keys only": test.#ComponentRender & _comp & {
	_page: _userPage
	_i:    1
	expect: output: spec: {
		valkeyRef: name: "cache"
		keys: ["%R~catalog:*"] @exact()
		commands: ["+@read", "-@dangerous"] @exact()
		passwordSecret?: _|_
	}
}

"the guide's user's cluster renders": test.#ComponentRender & _comp & {
	_page: _userPage
	expect: output: kind: "Valkey"
}

"the guide's backed-up cluster renders": test.#ComponentRender & _comp & {
	_page: _backupPage
	expect: output: spec: persistence: mode: "rdb"
}

"the guide's scheduled backup goes to SeaweedFS every night": test.#TraitRender & {
	let C = _backupPage.spec.components[0]
	definition: C.traits[0].type
	context: {name: C.name, appName: _backupPage.metadata.name, namespace: _backupPage.metadata.namespace, componentType: "valkey-v1alpha1-cluster"}
	workload: {apiVersion: "hyperspike.io/v1", kind: "Valkey", metadata: name: C.name}
	parameter: C.traits[0].properties
	expect: outputs: "scheduled-backup": spec: {
		schedule: "0 3 * * *"
		keep:     7
		template: {valkeyName: "sessions", destination: s3: {bucket: "valkey-backups", endpoint: "seaweedfs-s3.seaweedfs:8333", insecure: true, credentialsSecret: name: "backup-keys"}}
	}
}

"the guide's backup step makes a ValkeyBackup of sessions and waits": test.#WorkflowStepExec & {
	let S = _backupPage.spec.workflow.steps[1]
	definition: S.type
	crds: ["crds/valkey.yaml"]
	context: namespace: _backupPage.metadata.namespace
	parameter: S.properties
	expect: {
		phase: "running"
		resources: [{
			apiVersion: "hyperspike.io/v1"
			kind:       "ValkeyBackup"
			metadata: name: "sessions-\(strings.SliceRunes(hex.Encode(sha256.Sum256("valkey/sessions/test-step-id")), 0, 10))"
			spec: {valkeyName: "sessions", destination: s3: {bucket: "valkey-backups", credentialsSecret: name: "backup-keys"}}
		}]
	}
}

"the guide's restore loads the backup into a new cluster": test.#ComponentRender & _comp & {
	_page: _restorePage
	expect: output: spec: restore: backupName: "sessions-1a2b3c4d5e"
}

"the guide's connection reads sessions in valkey": test.#SourceExec & {
	let S = _connectionPage.spec.sources[0]
	definition: S.type
	crds: ["crds/valkey.yaml"]
	context: {name: _connectionPage.metadata.name, namespace: _connectionPage.metadata.namespace}
	parameter: S.properties
	resources: [{apiVersion: "hyperspike.io/v1", kind: "Valkey", metadata: {name: "sessions", namespace: "valkey"}, spec: {servicePassword: {name: "sessions-password", key: "password"}}, status: conditions: [{type: "Ready", status: "True"}]}]
	expect: output: {host: "sessions.valkey.svc", port: 6379, mode: "cluster", secret: "sessions-password", ready: true}
}
