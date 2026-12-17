import "vela/test"

_gi: {
	definition: "../crates/kubevirt/v1alpha1/definitions/golden-image"
	context: {name: "fedora", namespace: "images"}
}

"a nightly import kept as a DataSource of the component's name": test.#ComponentRender & _gi & {
	parameter: {registry: "docker://quay.io/containerdisks/fedora:latest", size: "10Gi"}
	expect: output: {
		apiVersion: "cdi.kubevirt.io/v1beta1"
		kind:       "DataImportCron"
		metadata: name: "fedora"
		spec: {
			managedDataSource: "fedora"
			schedule:          "0 3 * * *"
			importsToKeep:     3
			garbageCollect:    "Outdated"
			template: spec: {
				source: {registry: {url: "docker://quay.io/containerdisks/fedora:latest"} @exact()} @exact()
				storage: {resources: requests: storage: "10Gi"} @exact()
			}
		} @exact()
	}
}

"schedule, keep, class, credentials and CA pass through": test.#ComponentRender & _gi & {
	parameter: {
		registry:      "docker://registry.example.com/os/ubuntu:24.04"
		size:          "20Gi"
		schedule:      "0 */6 * * *"
		keep:          1
		storageClass:  "local-path"
		accessModes:   ["ReadWriteOnce"]
		secretRef:     "registry-auth"
		certConfigMap: "registry-ca"
	}
	expect: output: spec: {
		schedule:      "0 */6 * * *"
		importsToKeep: 1
		template: spec: {
			source: registry: {url: "docker://registry.example.com/os/ubuntu:24.04", secretRef: "registry-auth", certConfigMap: "registry-ca"} @exact()
			storage: {resources: requests: storage: "20Gi", storageClassName: "local-path", accessModes: ["ReadWriteOnce"]} @exact()
		}
	}
}

"refuses an image not from a registry": test.#ComponentRender & _gi & {
	parameter: {registry: "https://example.com/disk.img", size: "10Gi"}
	expect: error: _
}

"refuses keeping no imports": test.#ComponentRender & _gi & {
	parameter: {registry: "docker://quay.io/containerdisks/fedora:latest", size: "10Gi", keep: 0}
	expect: error: _
}

_p: {registry: "docker://quay.io/containerdisks/fedora:latest", size: "10Gi"}

"healthy once up to date, naming the import": test.#ComponentStatus & _gi & {
	parameter: _p
	observed: output: status: {
		conditions: [{type: "UpToDate", status: "True", message: "Latest import is up to date"}]
		lastImportedPVC: {name: "fedora-9f2c7b1e", namespace: "images"}
		lastImportTimestamp: "2026-12-17T03:00:12Z"
		currentImports: [{DataVolumeName: "fedora-9f2c7b1e", Digest: "sha256:9f2c7b1e"}]
	}
	expect: {
		healthy: true
		message: "Up to date: fedora-9f2c7b1e"
		details: {lastImport: "fedora-9f2c7b1e", lastImported: "2026-12-17T03:00:12Z", digest: "sha256:9f2c7b1e"}
	}
}

"not healthy while the first import runs, saying what CDI says": test.#ComponentStatus & _gi & {
	parameter: _p
	observed: output: status: conditions: [{type: "UpToDate", status: "False", message: "Import is progressing"}]
	expect: {healthy: false, message: "Importing: Import is progressing"}
}

"not healthy before CDI reports on it": test.#ComponentStatus & _gi & {
	parameter: _p
	observed: output: {}
	expect: {healthy: false, message: "Waiting for the first import", details: lastImport: ""}
}
