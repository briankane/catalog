import "vela/test"

_dv: {
	definition: "../crates/kubevirt/v1alpha1/definitions/data-volume"
	context: {name: "fedora-root", namespace: "apps"}
}

"a registry image into a volume of the cluster's default class": test.#ComponentRender & _dv & {
	parameter: {source: registry: url: "docker://quay.io/containerdisks/fedora:42", size: "10Gi"}
	expect: output: {
		apiVersion: "cdi.kubevirt.io/v1beta1"
		kind:       "DataVolume"
		metadata: name: "fedora-root"
		spec: {
			source: {registry: {url: "docker://quay.io/containerdisks/fedora:42"} @exact()} @exact()
			storage: {resources: requests: storage: "10Gi"} @exact()
		}
	}
}

"a URL with credentials and a CA, into a named class in block mode": test.#ComponentRender & _dv & {
	parameter: {
		source: http: {url: "https://images.example.com/disk.qcow2", secretRef: "images-auth", certConfigMap: "images-ca"}
		size:         "20Gi"
		storageClass: "ceph-block"
		accessModes: ["ReadWriteMany"]
		volumeMode: "Block"
	}
	expect: output: spec: {
		source: {http: {url: "https://images.example.com/disk.qcow2", secretRef: "images-auth", certConfigMap: "images-ca"} @exact()} @exact()
		storage: {resources: requests: storage: "20Gi", storageClassName: "ceph-block", accessModes: ["ReadWriteMany"], volumeMode: "Block"} @exact()
	}
}

"a clone takes this namespace by default": test.#ComponentRender & _dv & {
	parameter: {source: clone: name: "golden", size: "10Gi"}
	expect: output: spec: source: {pvc: {name: "golden", namespace: "apps"} @exact()} @exact()
}

"a clone from another namespace": test.#ComponentRender & _dv & {
	parameter: {source: clone: {name: "golden", namespace: "images"}, size: "10Gi"}
	expect: output: spec: source: pvc: namespace: "images"
}

"a blank volume": test.#ComponentRender & _dv & {
	parameter: {source: blank: {}, size: "1Gi"}
	expect: output: spec: source: {blank: {}} @exact()
}

"a volume waiting for an upload": test.#ComponentRender & _dv & {
	parameter: {source: upload: {}, size: "1Gi"}
	expect: output: spec: source: {upload: {}} @exact()
}

"refuses two sources": test.#ComponentRender & _dv & {
	parameter: {source: {blank: {}, upload: {}}, size: "1Gi"}
	expect: error: _
}

"refuses a registry URL without its scheme": test.#ComponentRender & _dv & {
	parameter: {source: registry: url: "quay.io/containerdisks/fedora:42", size: "10Gi"}
	expect: error: _
}

"refuses a size Kubernetes can't read": test.#ComponentRender & _dv & {
	parameter: {source: blank: {}, size: "ten gigs"}
	expect: error: _
}

_p: {source: blank: {}, size: "1Gi"}

"healthy once filled": test.#ComponentStatus & _dv & {
	parameter: _p
	observed: output: status: {phase: "Succeeded", progress: "100.0%"}
	expect: {healthy: true, message: "Ready", details: {phase: "Succeeded", progress: "100.0%"}}
}

"healthy while waiting for its first VM, saying so": test.#ComponentStatus & _dv & {
	parameter: _p
	observed: output: status: phase: "WaitForFirstConsumer"
	expect: {healthy: true, message: "Waiting for a VM to use it: its storage binds where the VM runs"}
}

"healthy and ready for an upload": test.#ComponentStatus & _dv & {
	parameter: _p
	observed: output: status: phase: "UploadReady"
	expect: {healthy: true, message: "Ready for an upload with virtctl image-upload"}
}

"not healthy while importing, with its progress": test.#ComponentStatus & _dv & {
	parameter: _p
	observed: output: status: {phase: "ImportInProgress", progress: "42.5%"}
	expect: {healthy: false, message: "ImportInProgress, 42.5%"}
}

"not healthy when the import fails, saying why": test.#ComponentStatus & _dv & {
	parameter: _p
	observed: output: status: {phase: "Failed", conditions: [{type: "Running", status: "False", message: "Unable to connect to http data source"}]}
	expect: {healthy: false, message: "Failed: Unable to connect to http data source"}
}

"not healthy before CDI reports on it": test.#ComponentStatus & _dv & {
	parameter: _p
	observed: output: {}
	expect: {healthy: false, message: "Pending"}
}

"not healthy while CDI can't make the claim, saying why": test.#ComponentStatus & _dv & {
	parameter: _p
	observed: output: status: conditions: [
		{type: "Bound", status: "False", reason: "ErrClaimNotValid", message: "no accessMode specified in StorageProfile local-path"},
		{type: "Running", status: "False"},
	]
	expect: {healthy: false, message: "Pending: no accessMode specified in StorageProfile local-path"}
}
