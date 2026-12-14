// Each case renders the YAML a docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_batch: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: batch
	  namespace: spark-jobs
	spec:
	  components:
	    - name: spark
	      type: spark/v1alpha1/service-account
	    - name: spark-pi
	      type: spark/v1alpha1/application
	      dependsOn: ["spark"]
	      properties:
	        mainClass: org.apache.spark.examples.SparkPi
	        mainApplicationFile: local:///opt/spark/examples/jars/spark-examples.jar
	        arguments: ["1000"]
	        executor:
	          instances: 2
	"""#)

"the application page's SparkPi renders on two executors, as the spark service account": test.#ComponentRender & {
	_c:         _batch.spec.components[1]
	definition: "spark/v1alpha1/application"
	context: {name: _c.name, namespace: _batch.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		mainClass: "org.apache.spark.examples.SparkPi"
		arguments: ["1000"]
		driver: serviceAccount: "spark"
		executor: instances:    2
	}
}

"the application page's service account renders the driver's Role": test.#ComponentRender & {
	_c:         _batch.spec.components[0]
	definition: "spark/v1alpha1/service-account"
	context: {name: _c.name, namespace: _batch.metadata.namespace}
	expect: outputs: binding: subjects: [{name: "spark", namespace: "spark-jobs"}]
}

_etl: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: etl
	  namespace: spark-jobs
	spec:
	  components:
	    - name: etl
	      type: spark/v1alpha1/application
	      properties:
	        type: Python
	        mainApplicationFile: local:///opt/app/etl.py
	        arguments: ["--date", "2026-12-13"]
	        volumes:
	          - name: app
	            mountPath: /opt/app
	            from:
	              configMap: etl-script
	        hadoopConf:
	          fs.s3a.endpoint: http://seaweedfs-s3.storage:8333
	          fs.s3a.path.style.access: "true"
	        deps:
	          packages: ["org.apache.hadoop:hadoop-aws:3.4.1"]
	        driver:
	          memory: 1g
	          env:
	            - name: AWS_ACCESS_KEY_ID
	              secret: {name: s3, key: access-key}
	            - name: AWS_SECRET_ACCESS_KEY
	              secret: {name: s3, key: secret-key}
	        executor:
	          instances: 3
	          memory: 2g
	          env:
	            - name: AWS_ACCESS_KEY_ID
	              secret: {name: s3, key: access-key}
	            - name: AWS_SECRET_ACCESS_KEY
	              secret: {name: s3, key: secret-key}
	        restartPolicy:
	          type: OnFailure
	          onFailureRetries: 2
	          onFailureRetryInterval: 30
	"""#)

"the application page's PySpark job renders its script volume, the keys by Secret reference and its retries": test.#ComponentRender & {
	_c:         _etl.spec.components[0]
	definition: "spark/v1alpha1/application"
	context: {name: _c.name, namespace: _etl.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		type: "Python"
		volumes: [{name: "app", configMap: name: "etl-script"}]
		driver: {
			memory: "1g"
			volumeMounts: [{name: "app", mountPath: "/opt/app"}]
			env: [{name: "AWS_ACCESS_KEY_ID", valueFrom: secretKeyRef: {name: "s3", key: "access-key"}}, {name: "AWS_SECRET_ACCESS_KEY", valueFrom: secretKeyRef: {name: "s3", key: "secret-key"}}] @exact()
		}
		executor: {instances: 3, memory: "2g"}
		restartPolicy: {type: "OnFailure", onFailureRetries: 2, onFailureRetryInterval: 30} @exact()
	}
}

_nightly: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: nightly
	  namespace: spark-jobs
	spec:
	  components:
	    - name: nightly-pi
	      type: spark/v1alpha1/scheduled-application
	      properties:
	        schedule: "0 2 * * *"
	        timeZone: Europe/Dublin
	        concurrencyPolicy: Forbid
	        successfulRunHistoryLimit: 3
	        template:
	          mainClass: org.apache.spark.examples.SparkPi
	          mainApplicationFile: local:///opt/spark/examples/jars/spark-examples.jar
	          arguments: ["100"]
	"""#)

"the scheduled-application page's nightly run renders": test.#ComponentRender & {
	_c:         _nightly.spec.components[0]
	definition: "spark/v1alpha1/scheduled-application"
	context: {name: _c.name, namespace: _nightly.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		schedule:                  "0 2 * * *"
		timeZone:                  "Europe/Dublin"
		concurrencyPolicy:         "Forbid"
		successfulRunHistoryLimit: 3
		template: arguments: ["100"]
	}
}

_notebook: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: notebook
	  namespace: analytics
	spec:
	  components:
	    - name: spark
	      type: spark/v1alpha1/service-account
	    - name: notebook
	      type: spark/v1alpha1/connect
	      dependsOn: ["spark"]
	      properties:
	        server:
	          memory: 2g
	        executor:
	          instances: 2
	        dynamicAllocation:
	          minExecutors: 1
	          maxExecutors: 8
	        sparkConf:
	          spark.sql.shuffle.partitions: "64"
	"""#)

"the connect page's server renders, growing to eight executors": test.#ComponentRender & {
	_c:         _notebook.spec.components[1]
	definition: "spark/v1alpha1/connect"
	context: {name: _c.name, namespace: _notebook.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		server: memory:      "2g"
		executor: instances: 2
		dynamicAllocation: {enabled: true, minExecutors: 1, maxExecutors: 8} @exact()
	}
}

_access: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: spark-access
	  namespace: spark-jobs
	spec:
	  components:
	    - name: spark
	      type: spark/v1alpha1/service-account
	      properties:
	        imagePullSecrets: ["registry"]
	"""#)

"the service-account page's account renders with its pull secret": test.#ComponentRender & {
	_c:         _access.spec.components[0]
	definition: "spark/v1alpha1/service-account"
	context: {name: _c.name, namespace: _access.metadata.namespace}
	parameter: _c.properties
	expect: output: imagePullSecrets: [{name: "registry"}]
}

_shop: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: reports
	spec:
	  components:
	    - name: spark
	      type: spark/v1alpha1/service-account
	    - name: etl
	      type: spark/v1alpha1/application
	      properties:
	        mainClass: org.apache.spark.examples.SparkPi
	        mainApplicationFile: local:///opt/spark/examples/jars/spark-examples.jar
	        arguments: ["200"]
	    - name: report
	      type: webservice
	      properties:
	        image: nginx:1.27
	        ports:
	          - port: 80
	  workflow:
	    steps:
	      - name: access
	        type: apply-component
	        properties:
	          component: spark
	      - name: etl
	        type: apply-component
	        properties:
	          component: etl
	      - name: wait-for-etl
	        type: spark/v1alpha1/wait
	        timeout: 30m
	        properties:
	          application: etl
	      - name: report
	        type: apply-component
	        properties:
	          component: report
	"""#)

"the wait page's step waits for the etl run its Application makes": test.#WorkflowStepExec & {
	definition: "spark/v1alpha1/wait"
	crds: ["crds/spark.yaml"]
	context: namespace: _shop.metadata.namespace
	parameter: _shop.spec.workflow.steps[2].properties
	expect: {phase: "running", message: "Waiting for SparkApplication etl in reports"}
}

"the wait page's etl run renders": test.#ComponentRender & {
	_c:         _shop.spec.components[1]
	definition: "spark/v1alpha1/application"
	context: {name: _c.name, namespace: _shop.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: arguments: ["200"]
}

_prep: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: prep
	  namespace: spark-jobs
	spec:
	  components:
	    - name: spark
	      type: spark/v1alpha1/service-account
	    - name: prep-data
	      type: spark/v1alpha1/application
	      dependsOn: ["spark"]
	      properties:
	        type: Python
	        mainApplicationFile: local:///opt/app/prep.py
	        volumes:
	          - name: code
	            mountPath: /opt/app
	            from:
	              configMap: prep-script
	          - name: data
	            mountPath: /data
	            from:
	              newClaim:
	                name: training-data
	                size: 10Gi
	"""#)

"the guide's run makes the claim its training set goes on": test.#ComponentRender & {
	_c:         _prep.spec.components[1]
	definition: "spark/v1alpha1/application"
	context: {name: _c.name, namespace: _prep.metadata.namespace, appName: _prep.metadata.name}
	parameter: _c.properties
	expect: {
		output: spec: volumes: [{name: "code", configMap: name: "prep-script"}, {name: "data", persistentVolumeClaim: claimName: "training-data"}]
		outputs: {"claim-training-data": {kind: "PersistentVolumeClaim", metadata: name: "training-data", spec: resources: requests: storage: "10Gi"}} @exact()
	}
}
