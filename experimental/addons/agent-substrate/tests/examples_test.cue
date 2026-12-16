// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_workers: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: agent-workers
	  namespace: team-a
	spec:
	  components:
	    - name: workers
	      type: agent-substrate/v1alpha1/worker-pool
	      properties:
	        replicas: 2
	        resources:
	          requests:
	            cpu: "2"
	            memory: 4Gi
	        nodeSelector:
	          workload: sandboxes
	        tolerations:
	          - key: ate.dev/sandboxClass
	            operator: Exists
	            effect: NoSchedule
	"""#)

"the worker-pool page's team pool: two workers on nodes kept for sandboxes": test.#ComponentRender & {
	_c:         _workers.spec.components[0]
	definition: "agent-substrate/v1alpha1/worker-pool"
	context: {name: _c.name, namespace: _workers.metadata.namespace}
	parameter: _c.properties
	expect: output: {
		metadata: {name: "workers", namespace: "team-a"}
		spec: {
			replicas: 2
			sandboxClasses: [{name: "gvisor"}]
			workerImage: "ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.1"
			template: {
				resources: requests: {cpu: "2", memory: "4Gi"}
				nodeSelector: workload: "sandboxes"
				tolerations: [{key: "ate.dev/sandboxClass", operator: "Exists", effect: "NoSchedule"}]
			}
		}
	}
}

_pinned: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: gvisor-pinned
	  namespace: vela-system
	spec:
	  components:
	    - name: gvisor-pinned
	      type: agent-substrate/v1alpha1/sandbox-config
	      properties:
	        class: gvisor
	        defaultVersion: v20261102
	        versions:
	          - name: v20261102
	            assets:
	              - arch: amd64
	                name: gvisor
	                url: s3://agent-snapshots/gvisor/20261102.0/x86_64/gvisor.tar.zstd
	                sha256: 4f1c2b8e0a6d9e3f7b5a1c0d2e4f6a8b9c1d3e5f7a9b0c2d4e6f8a0b1c3d5e7f
	              - arch: arm64
	                name: gvisor
	                url: s3://agent-snapshots/gvisor/20261102.0/aarch64/gvisor.tar.zstd
	                sha256: 9a8b7c6d5e4f3a2b1c0d9e8f7a6b5c4d3e2f1a0b9c8d7e6f5a4b3c2d1e0f9a8b
	"""#)

"the sandbox-config page's pinned gVisor: assets by architecture, not the class's default": test.#ComponentRender & {
	_c:         _pinned.spec.components[0]
	definition: "agent-substrate/v1alpha1/sandbox-config"
	context: name: _c.name
	parameter: _c.properties
	expect: output: {
		metadata: {name: "gvisor-pinned", annotations?: "sandboxconfig.ate.dev/is-class-default"?: _|_}
		spec: {
			sandboxClass:   "gvisor"
			defaultVersion: "v20261102"
			versions: [{
				name:  "v20261102"
				state: "Enabled"
				assets: {
					amd64: gvisor: url: "s3://agent-snapshots/gvisor/20261102.0/x86_64/gvisor.tar.zstd"
					arm64: gvisor: url: "s3://agent-snapshots/gvisor/20261102.0/aarch64/gvisor.tar.zstd"
				}
			}]
		}
	}
}
