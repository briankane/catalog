import "vela/test"

// A volume from newClaim is a PersistentVolumeClaim the component makes and mounts; from persistentVolumeClaim names one
// made elsewhere. The application and the schedule share the code, so each is held to the same claim.
_app: {
	definition: "spark/v1alpha1/application"
	context: {name: "prep-data", namespace: "ml"}
	parameter: {
		mainApplicationFile: "local:///opt/app/prep.py"
		...
	}
}

_scheduled: {
	definition: "spark/v1alpha1/scheduled-application"
	context: {name: "nightly-prep", namespace: "ml"}
	parameter: {
		schedule: "0 2 * * *"
		template: {
			mainApplicationFile: "local:///opt/app/prep.py"
			...
		}
		...
	}
}

_claimPVC: {
	@exact()
	apiVersion: "v1"
	kind:       "PersistentVolumeClaim"
	metadata: name: "training-data"
	spec: {
		accessModes: ["ReadWriteOnce"] @exact()
		resources: {requests: {storage: "1Gi"} @exact()} @exact()
	} @exact()
}

_claimVols: [
	{name: "data", mountPath: "/data", from: newClaim: {name: "training-data", size: "1Gi"}},
	{name: "models", mountPath: "/models", mountOn: "driver", from: persistentVolumeClaim: "models"},
]

_claimPodVols: [
	{@exact(), name: "data", persistentVolumeClaim: {claimName: "training-data"} @exact()},
	{@exact(), name: "models", persistentVolumeClaim: {claimName: "models"} @exact()},
]

"an application makes a newClaim beside it and mounts it, and only names a persistentVolumeClaim": test.#ComponentRender & _app & {
	parameter: volumes: _claimVols
	expect: {
		output: spec: {
			volumes: _claimPodVols @exact()
			driver: {
				volumeMounts: [{name: "data", mountPath: "/data"}, {name: "models", mountPath: "/models"}] @exact()
			}
			executor: {
				volumeMounts: [{name: "data", mountPath: "/data"}] @exact()
			}
		}
		outputs: {"claim-training-data": _claimPVC} @exact()
	}
}

"a schedule makes the same claim once, for every run to mount": test.#ComponentRender & _scheduled & {
	parameter: template: volumes: _claimVols
	expect: {
		output: spec: template: {
			volumes: _claimPodVols @exact()
		}
		outputs: {"claim-training-data": _claimPVC} @exact()
	}
}

"a newClaim's access mode and StorageClass": test.#ComponentRender & _app & {
	parameter: volumes: [{name: "shared", mountPath: "/shared", from: newClaim: {name: "shared", size: "50Gi", accessMode: "ReadWriteMany", storageClass: "nfs"}}]
	expect: outputs: "claim-shared": {
		spec: {
			accessModes: ["ReadWriteMany"] @exact()
			storageClassName: "nfs"
			resources: requests: storage: "50Gi"
		} @exact()
	}
}

"no newClaim, no claim made": test.#ComponentRender & _app & {
	parameter: volumes: [{name: "data", mountPath: "/data", from: persistentVolumeClaim: "training-data"}]
	expect: {
		outputs: {} @exact()
	}
}

"refuses two volumes making one claim": test.#ComponentRender & _app & {
	parameter: volumes: [
		{name: "a", mountPath: "/a", from: newClaim: {name: "data", size: "1Gi"}},
		{name: "b", mountPath: "/b", from: newClaim: {name: "data", size: "1Gi"}},
	]
	expect: error: =~"volumes a and b both make claim data: make it in one and name it with persistentVolumeClaim in the other"
}

"refuses two volumes making one claim in a schedule too": test.#ComponentRender & _scheduled & {
	parameter: template: volumes: [
		{name: "a", mountPath: "/a", from: newClaim: {name: "data", size: "1Gi"}},
		{name: "b", mountPath: "/b", from: newClaim: {name: "data", size: "2Gi"}},
	]
	expect: error: =~"volumes a and b both make claim data"
}
