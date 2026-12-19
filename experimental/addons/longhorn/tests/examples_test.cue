// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "longhorn/v1alpha1/" + strings.TrimPrefix(_c.type, "longhorn/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name, appNamespace: _page.metadata.namespace}
	parameter: _c.properties
}

// _trait renders the page's longhorn trait on the workload its component would make.
_trait: {
	_page: _
	_c:    _page.spec.components[0]
	_t: [for t in _c.traits if strings.HasPrefix(t.type, "longhorn/") {t}][0]
	_replicas:  *1 | int
	definition: "longhorn/v1alpha1/" + strings.TrimPrefix(_t.type, "longhorn/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name, appNamespace: _page.metadata.namespace}
	_workload: *{apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name, spec: {replicas: _replicas, template: spec: containers: [{name: _c.name, image: _c.properties.image}]}} | {...}
	workload:  _workload
	parameter: _t.properties
}

_storageClassPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: longhorn-fast
	  namespace: vela-system
	spec:
	  components:
	    - name: longhorn-fast
	      type: longhorn/v1alpha1/storage-class
	      properties:
	        replicas: 2
	        dataLocality: best-effort
	        fsType: xfs
	        recurringJobs:
	          - name: critical
	            group: true
	        snapshotClass:
	          type: bak
	"""#)

_recurringJobPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: longhorn-jobs
	  namespace: vela-system
	spec:
	  components:
	    - name: nightly-backup
	      type: longhorn/v1alpha1/recurring-job
	      properties:
	        task: backup
	        cron: "0 2 * * *"
	        retain: 14
	        groups:
	          - critical
	"""#)

_backupTargetPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: longhorn-offsite
	  namespace: vela-system
	spec:
	  components:
	    - name: offsite
	      type: longhorn/v1alpha1/backup-target
	      properties:
	        url: s3://longhorn-offsite@eu-west-1/backups
	        credentialSecret: longhorn-offsite-credentials
	        pollInterval: 30m
	"""#)

_volumePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop:2.4.0
	        cpu: "0.5"
	      traits:
	        - type: scaler
	          properties:
	            replicas: 3
	        - type: longhorn/v1alpha1/volume
	          properties:
	            volumes:
	              - name: uploads
	                mountPath: /srv/uploads
	                storageClass: longhorn
	                size: 50Gi
	                accessMode: ReadWriteMany
	                restoreFrom:
	                  snapshot: uploads-20261218
	                recurringJobs:
	                  - name: critical
	                    group: true
	"""#)

_backupPolicyPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: shop
	spec:
	  components:
	    - name: orders-db
	      type: k8s-objects
	      properties:
	        objects:
	          - apiVersion: apps/v1
	            kind: StatefulSet
	            metadata:
	              name: orders-db
	            spec:
	              serviceName: orders-db
	              selector:
	                matchLabels:
	                  app: orders-db
	              template:
	                metadata:
	                  labels:
	                    app: orders-db
	                spec:
	                  containers:
	                    - name: postgres
	                      image: postgres:17
	              volumeClaimTemplates:
	                - metadata:
	                    name: data
	                  spec:
	                    accessModes: [ReadWriteOnce]
	                    storageClassName: longhorn
	                    resources:
	                      requests:
	                        storage: 20Gi
	      traits:
	        - type: longhorn/v1alpha1/backup-policy
	          properties:
	            recurringJobs:
	              - name: nightly-backup
	              - name: critical
	                group: true
	"""#)

_indexClassesPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: longhorn-storage
	  namespace: vela-system
	spec:
	  components:
	    - name: nightly-backup
	      type: longhorn/v1alpha1/recurring-job
	      properties:
	        cron: "0 2 * * *"
	        retain: 14
	    - name: longhorn
	      type: longhorn/v1alpha1/storage-class
	      properties:
	        replicas: 3
	        recurringJobs:
	          - name: nightly-backup
	        snapshotClass: {}
	"""#)

_indexVolumesPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: db
	      type: webservice
	      properties:
	        image: postgres:17
	      traits:
	        - type: longhorn/v1alpha1/volume
	          properties:
	            volumes:
	              - name: db-data
	                mountPath: /var/lib/postgresql/data
	                storageClass: longhorn
	                size: 20Gi
	"""#)

"storage-class page: two copies near the pod, on xfs, in the critical group, backups through snapshots": test.#ComponentRender & _comp & {
	_page: _storageClassPage
	expect: {
		output: {
			metadata: name: "longhorn-fast"
			parameters: {numberOfReplicas: "2", dataLocality: "best-effort", fsType: "xfs", recurringJobSelector: #"[{"name":"critical","isGroup":true}]"#}
		}
		outputs: "snapshot-class": {metadata: name: "longhorn-fast", parameters: type: "bak"}
	}
}

"recurring-job page: a nightly backup keeping fourteen, for the critical group": test.#ComponentRender & _comp & {
	_page: _recurringJobPage
	expect: output: spec: {name: "nightly-backup", task: "backup", cron: "0 2 * * *", retain: 14, groups: ["critical"]}
}

"backup-target page: an S3 bucket in eu-west-1, its keys by Secret name": test.#ComponentRender & _comp & {
	_page: _backupTargetPage
	expect: output: {
		metadata: {name: "offsite", namespace: "longhorn-system"}
		spec: {backupTargetURL: "s3://longhorn-offsite@eu-west-1/backups", credentialSecret: "longhorn-offsite-credentials", pollInterval: "30m"}
	}
}

"volume page: a shared upload claim for three replicas, from a snapshot, in the critical group": test.#TraitRender & _trait & {
	_page:     _volumePage
	_replicas: _volumePage.spec.components[0].traits[0].properties.replicas
	expect: {
		outputs: "pvc-uploads": {
			metadata: {name: "uploads", labels: "recurring-job-group.longhorn.io/critical": "enabled"}
			spec: {
				accessModes: ["ReadWriteMany"]
				storageClassName: "longhorn"
				resources: requests: storage: "50Gi"
				dataSource: {apiGroup: "snapshot.storage.k8s.io", kind: "VolumeSnapshot", name: "uploads-20261218"}
			}
		}
		output: spec: template: spec: containers: [{volumeMounts: [{name: "pvc-uploads", mountPath: "/srv/uploads"}]}]
	}
}

"backup-policy page: the StatefulSet's claim template labelled for nightly-backup and the critical group": test.#TraitRender & _trait & {
	_page:     _backupPolicyPage
	_workload: _backupPolicyPage.spec.components[0].properties.objects[0]
	expect: output: spec: volumeClaimTemplates: [{metadata: {name: "data", labels: {
		"recurring-job.longhorn.io/source":         "enabled"
		"recurring-job.longhorn.io/nightly-backup": "enabled"
		"recurring-job-group.longhorn.io/critical": "enabled"
	}}}]
}

"overview's classes: a nightly backup keeping fourteen": test.#ComponentRender & _comp & {
	_page: _indexClassesPage
	expect: output: spec: {name: "nightly-backup", cron: "0 2 * * *", retain: 14}
}

"overview's classes: three copies, the nightly backup, a snapshot class": test.#ComponentRender & _comp & {
	_page: _indexClassesPage
	_i:    1
	expect: {
		output: {metadata: name: "longhorn", parameters: {numberOfReplicas: "3", recurringJobSelector: #"[{"name":"nightly-backup","isGroup":false}]"#}}
		outputs: "snapshot-class": parameters: type: "snap"
	}
}

"overview's volumes: a 20Gi claim for postgres": test.#TraitRender & _trait & {
	_page: _indexVolumesPage
	expect: {
		outputs: "pvc-db-data": spec: {accessModes: ["ReadWriteOnce"], storageClassName: "longhorn", resources: requests: storage: "20Gi"}
		output: spec: template: spec: containers: [{volumeMounts: [{name: "pvc-db-data", mountPath: "/var/lib/postgresql/data"}]}]
	}
}
