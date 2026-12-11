// Each case renders the YAML the guide shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_bucketPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: loki-bucket
	  namespace: o11y-system
	spec:
	  components:
	    - name: logs
	      type: seaweedfs/v1alpha1/bucket
	      properties:
	        cluster:
	          name: shared
	          namespace: storage
	        key:
	          secret: logs-s3
	"""#)

_alertPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: orders
	  namespace: shop
	spec:
	  components:
	    - name: orders-log-alerts
	      type: loki/v1alpha1/alert-rules
	      properties:
	        alerts:
	          - name: OrdersPanicking
	            expr: sum(count_over_time({vector_namespace="shop"} |= "panic" [5m])) > 0
	            for: 2m
	            severity: critical
	            summary: orders is logging panics
	"""#)

_fileLogsPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: legacy
	  namespace: shop
	spec:
	  components:
	    - name: legacy
	      type: webservice
	      properties:
	        image: busybox:1.37
	        cmd: ["sh", "-c", "while true; do echo \"$(date) hello\" >> /var/log/app/app.log; sleep 5; done"]
	      traits:
	        - type: file-logs
	          properties:
	            path: /var/log/app/app.log
	"""#)

"the guide's alert rule renders": test.#ComponentRender & {
	definition: "../crates/loki/v1alpha1/definitions/alert-rules"
	context: {name: _alertPage.spec.components[0].name, namespace: _alertPage.metadata.namespace}
	parameter: _alertPage.spec.components[0].properties
	expect: output: data: "shop-orders-log-alerts.yaml": =~"alert: OrdersPanicking"
}

"the guide's file-logs trait renders": test.#TraitRender & {
	definition: "../definitions/file-logs"
	context: {name: _fileLogsPage.spec.components[0].name, namespace: _fileLogsPage.metadata.namespace, cluster: "local"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "legacy", spec: template: spec: containers: [{name: "legacy", image: "busybox:1.37"}]}
	parameter: _fileLogsPage.spec.components[0].traits[0].properties
	expect: outputs: config: data: "vector.yaml": =~"/data/var/log/app/app.log"
}

// The bucket is the seaweedfs addon's; its name and Secret are the ones the guide's enable line gives Loki.
"the guide's bucket names the Secret Loki reads": {
	_c: _bucketPage.spec.components[0]
	_c: {name: "logs", type: "seaweedfs/v1alpha1/bucket", properties: key: secret: "logs-s3"}
}
