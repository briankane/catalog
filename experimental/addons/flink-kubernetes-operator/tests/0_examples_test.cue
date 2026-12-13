// Each case renders, or runs, the YAML its docs page shows, character for character: change the two together. The
// file sorts with the step tests, ahead of the rest.

import (
	"encoding/yaml"
	"vela/test"
)

_deploymentPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: fraud
	  namespace: streaming
	spec:
	  components:
	    - name: fraud-detector
	      type: flink/v1alpha1/deployment
	      properties:
	        job:
	          jarURI: local:///opt/flink/examples/streaming/StateMachineExample.jar
	          parallelism: 2
	        jobManager:
	          cpu: 0.5
	        taskManager:
	          cpu: 0.5
	          slots: 2
	"""#)

_deploymentStatePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: fraud
	  namespace: streaming
	spec:
	  components:
	    - name: fraud-detector
	      type: flink/v1alpha1/deployment
	      properties:
	        image: flink:1.20.3
	        flinkVersion: v1_20
	        job:
	          jarURI: local:///opt/flink/examples/streaming/StateMachineExample.jar
	          parallelism: 2
	          upgradeMode: last-state
	        checkpoints:
	          dir: s3://flink/checkpoints
	          interval: 30s
	        savepointsDir: s3://flink/savepoints
	        highAvailability: true
	        autoscaler:
	          targetUtilization: 0.6
	        env:
	          - name: ENABLE_BUILT_IN_PLUGINS
	            value: flink-s3-fs-presto-1.20.3.jar
	"""#)

_sessionJobPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: analytics
	  namespace: analytics
	spec:
	  components:
	    - name: session
	      type: flink/v1alpha1/deployment
	      properties:
	        mode: session
	        jobManager:
	          cpu: 0.5
	        taskManager:
	          cpu: 0.5
	          slots: 4
	    - name: top-speed
	      type: flink/v1alpha1/session-job
	      dependsOn: [session]
	      properties:
	        deployment: session
	        job:
	          jarURI: https://repo1.maven.org/maven2/org/apache/flink/flink-examples-streaming/1.20.3/flink-examples-streaming-1.20.3-TopSpeedWindowing.jar
	          parallelism: 2
	"""#)

_snapshotPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: fraud
	  namespace: streaming
	spec:
	  components:
	    - name: flink-data
	      type: k8s-objects
	      properties:
	        objects:
	          - apiVersion: v1
	            kind: PersistentVolumeClaim
	            metadata:
	              name: flink-data
	            spec:
	              accessModes: [ReadWriteOnce]
	              resources:
	                requests:
	                  storage: 1Gi
	    - name: fraud-detector
	      type: flink/v1alpha1/deployment
	      properties:
	        job:
	          jarURI: local:///opt/flink/examples/streaming/StateMachineExample.jar
	          parallelism: 2
	          upgradeMode: savepoint
	        checkpoints:
	          dir: file:///flink-data/checkpoints
	        savepointsDir: file:///flink-data/savepoints
	        jobManager:
	          cpu: 0.5
	        taskManager:
	          cpu: 0.5
	          slots: 2
	        podTemplate:
	          spec:
	            securityContext:
	              fsGroup: 9999
	            containers:
	              - name: flink-main-container
	                volumeMounts:
	                  - name: flink-data
	                    mountPath: /flink-data
	            volumes:
	              - name: flink-data
	                persistentVolumeClaim:
	                  claimName: flink-data
	  workflow:
	    steps:
	      - name: storage
	        type: apply-component
	        properties:
	          component: flink-data
	      - name: deploy
	        type: apply-component
	        properties:
	          component: fraud-detector
	      - name: savepoint
	        type: flink/v1alpha1/snapshot
	        timeout: 10m
	        outputs:
	          - name: savepoint-path
	            valueFrom: path
	        properties:
	          deployment: fraud-detector
	"""#)

_render: {
	_app: {...}
	_i: int
	let C = _app.spec.components[_i]
	definition: C.type
	parameter:  C.properties
	context: {name: C.name, namespace: _app.metadata.namespace, appName: _app.metadata.name}
}

"the deployment page's job runs the state machine example on two slots": test.#ComponentRender & (_render & {_app: _deploymentPage, _i: 0}) & {
	expect: output: spec: {
		image:        "flink:1.20"
		flinkVersion: "v1_20"
		job: {jarURI: "local:///opt/flink/examples/streaming/StateMachineExample.jar", parallelism: 2}
		jobManager: resource: cpu: 0.5
		taskManager: resource: cpu: 0.5
		flinkConfiguration: "taskmanager.numberOfTaskSlots": "2"
	}
}

"the deployment page's last-state job keeps its state in S3, with the S3 plugin": test.#ComponentRender & (_render & {_app: _deploymentStatePage, _i: 0}) & {
	expect: output: spec: {
		image: "flink:1.20.3"
		job: upgradeMode: "last-state"
		flinkConfiguration: {
			"execution.checkpointing.dir":           "s3://flink/checkpoints"
			"execution.checkpointing.interval":      "30s"
			"execution.checkpointing.savepoint-dir": "s3://flink/savepoints"
			"high-availability.type":                "kubernetes"
			"high-availability.storageDir":          "s3://flink/checkpoints/ha"
			"job.autoscaler.enabled":                "true"
			"job.autoscaler.utilization.target":     "0.6"
			"containerized.master.env.ENABLE_BUILT_IN_PLUGINS":      "flink-s3-fs-presto-1.20.3.jar"
			"containerized.taskmanager.env.ENABLE_BUILT_IN_PLUGINS": "flink-s3-fs-presto-1.20.3.jar"
		}
	}
}

"the session-job page's session cluster runs no job": test.#ComponentRender & (_render & {_app: _sessionJobPage, _i: 0}) & {
	expect: output: spec: {
		job?: _|_
		flinkConfiguration: "taskmanager.numberOfTaskSlots": "4"
	}
}

"the session-job page's job goes to the session cluster": test.#ComponentRender & (_render & {_app: _sessionJobPage, _i: 1}) & {
	expect: output: spec: {deploymentName: "session", job: parallelism: 2}
}

"the snapshot page's deployment writes savepoints to the volume": test.#ComponentRender & (_render & {_app: _snapshotPage, _i: 1}) & {
	expect: output: spec: {
		job: upgradeMode: "savepoint"
		flinkConfiguration: {
			"state.savepoints.dir":        "file:///flink-data/savepoints"
			"state.checkpoints.dir":       "file:///flink-data/checkpoints"
			"execution.checkpointing.dir": "file:///flink-data/checkpoints"
		}
		podTemplate: spec: volumes: [{name: "flink-data", persistentVolumeClaim: claimName: "flink-data"}]
	}
}

"the snapshot page's step takes a savepoint of fraud-detector": test.#WorkflowStepExec & {
	_s:         _snapshotPage.spec.workflow.steps[2]
	definition: _s.type
	crds: ["crds/flinkstatesnapshots.yaml"]
	context: {namespace: _snapshotPage.metadata.namespace, appName: _snapshotPage.metadata.name}
	parameter: _s.properties
	expect: resources: [{
		apiVersion: "flink.apache.org/v1beta1"
		kind:       "FlinkStateSnapshot"
		metadata: {name: "fraud-detector-test-step-id", namespace: "streaming"}
		spec: jobReference: {kind: "FlinkDeployment", name: "fraud-detector"}
	}]
}
