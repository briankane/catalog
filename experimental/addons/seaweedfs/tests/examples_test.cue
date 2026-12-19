// Each case renders the YAML the mirror step's page shows, character for character: change the two together.
import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/yaml"
	"strings"
	"vela/test"
)

_cephPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: leave-minio
	  namespace: storage
	spec:
	  components: []
	  workflow:
	    steps:
	      - name: copy
	        type: seaweedfs/v1alpha1/mirror
	        properties:
	          source:
	            endpoint: https://minio.minio-tenant.svc
	            credentials:
	              secret: minio-keys
	            ca:
	              secret: minio-ca
	          destination:
	            s3:
	              endpoint: http://rook-ceph-rgw-store.rook-ceph.svc
	              credentials:
	                secret: ceph-keys
	                accessKeyIdKey: AWS_ACCESS_KEY_ID
	                secretAccessKeyKey: AWS_SECRET_ACCESS_KEY
	"""#)

_bucketPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: photos
	  namespace: shop
	spec:
	  components:
	    - name: files
	      type: seaweedfs/v1alpha1/cluster
	    - name: photos
	      type: seaweedfs/v1alpha1/bucket
	      properties:
	        cluster:
	          name: files
	  workflow:
	    steps:
	      - name: store
	        type: deploy
	      - name: copy
	        type: seaweedfs/v1alpha1/mirror
	        properties:
	          source:
	            endpoint: https://minio.minio-tenant.svc
	            buckets: ["photos"]
	            credentials:
	              secret: minio-keys
	          destination:
	            seaweedfs:
	              bucket: photos
	"""#)

_pageJob: {
	ns:  string
	out: "mirror-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(ns)/test-step-id")), 0, 10))"
}

_pageStep: {
	_page:      _
	_i:         int
	_s:         _page.spec.workflow.steps[_i]
	definition: _s.type
	crds: ["crds/buckets.yaml", "crds/s3credentials.yaml"]
	context: namespace: _page.metadata.namespace
	parameter: _s.properties
}

"the mirror page's first example copies every MinIO bucket to Ceph, trusting MinIO's CA": test.#WorkflowStepExec & _pageStep & {
	_page: _cephPage
	_i:    0
	expect: {
		phase:   "running"
		message: "Mirror to http://rook-ceph-rgw-store.rook-ceph.svc: running in Job \((_pageJob & {ns: "storage"}).out)"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: name: (_pageJob & {ns: "storage"}).out
			spec: template: spec: {
				containers: [{env: [{name: "BUCKETS", value: "*"}, {name: "RCLONE_CONFIG_SRC_ENDPOINT", value: "https://minio.minio-tenant.svc"}] @contains()}]
				volumes: [_, {secret: secretName: "minio-keys"}, {secret: secretName: "minio-ca"}, {secret: {secretName: "ceph-keys", items: [{key: "AWS_ACCESS_KEY_ID"}, {key: "AWS_SECRET_ACCESS_KEY"}]}}] @exact()
			}
		}]
	}
}

"the mirror page's second example copies one bucket into the bucket component's bucket": test.#WorkflowStepExec & _pageStep & {
	_page: _bucketPage
	_i:    1
	resources: [{
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "Bucket"
		metadata: {name: "photos", namespace: "shop"}
		spec: {name: "photos", seaweedRef: name: "files"}
	}, {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "S3Credentials"
		metadata: {name: "photos", namespace: "shop"}
		spec: {seaweedRef: name: "files", secretRef: {name: "photos-s3", accessKeyField: "accessKey", secretKeyField: "secretKey"}}
		status: conditions: [{type: "Ready", status: "True", reason: "R", message: "", lastTransitionTime: "2026-12-19T10:00:00Z"}]
	}]
	expect: {
		message: "Mirror to http://files-s3.shop.svc:8333: running in Job \((_pageJob & {ns: "shop"}).out)"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: name: (_pageJob & {ns: "shop"}).out
			spec: template: spec: containers: [{env: [{name: "BUCKETS", value: "photos"}, {name: "TARGET", value: "photos"}] @contains()}]
		}]
	}
}

"the mirror page's second example's bucket is the step's bucket component": test.#ComponentRender & {
	_c:         _bucketPage.spec.components[1]
	definition: _c.type
	context: {name: _c.name, namespace: _bucketPage.metadata.namespace}
	parameter: _c.properties
	expect: output: {kind: "Bucket", metadata: name: "photos", spec: seaweedRef: name: "files"}
}
