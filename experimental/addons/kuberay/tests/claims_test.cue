import "vela/test"

// A volume's newClaim is a PersistentVolumeClaim the component makes and mounts; claim names one made elsewhere. The
// three components share the code, so each is held to the same claim.
_claimCtx: context: {name: "c", namespace: "ml", appName: "app"}

_claimPVC: {
	@exact()
	apiVersion: "v1"
	kind:       "PersistentVolumeClaim"
	metadata: name: "models"
	spec: {
		accessModes: ["ReadWriteOnce"] @exact()
		resources: {requests: {storage: "1Gi"} @exact()} @exact()
	} @exact()
}

_claimVols: [
	{name: "data", mountPath: "/data", claim: "training-data"},
	{name: "models", mountPath: "/models", newClaim: {name: "models", size: "1Gi"}},
]

_claimPodVols: [
	{@exact(), name: "data", persistentVolumeClaim: {claimName: "training-data"} @exact()},
	{@exact(), name: "models", persistentVolumeClaim: {claimName: "models"} @exact()},
]

"ray-cluster makes a newClaim beside the cluster and mounts it, and only names a claim": test.#ComponentRender & _claimCtx & {
	definition: "kuberay/v1alpha1/ray-cluster"
	parameter: {volumes: _claimVols, workerGroups: [{name: "cpu"}]}
	expect: {
		output: spec: {
			headGroupSpec: template: spec: {
				volumes: _claimPodVols @exact()
			}
			workerGroupSpecs: [{template: spec: {
				volumes: _claimPodVols @exact()
			}}]
		}
		outputs: {"claim-models": _claimPVC} @exact()
	}
}

"ray-job makes the same claim from the same volumes": test.#ComponentRender & _claimCtx & {
	definition: "kuberay/v1alpha1/ray-job"
	parameter: {entrypoint: "python x.py", cluster: volumes: _claimVols}
	expect: {
		output: spec: rayClusterSpec: headGroupSpec: template: spec: {
			volumes: _claimPodVols @exact()
		}
		outputs: {"claim-models": _claimPVC} @exact()
	}
}

"ray-service makes the same claim from the same volumes": test.#ComponentRender & _claimCtx & {
	definition: "kuberay/v1alpha1/ray-service"
	parameter: {applications: [{name: "a", importPath: "a:app"}], cluster: volumes: _claimVols}
	expect: {
		output: spec: rayClusterConfig: headGroupSpec: template: spec: {
			volumes: _claimPodVols @exact()
		}
		outputs: {"claim-models": _claimPVC} @exact()
	}
}

"a newClaim's access mode and StorageClass": test.#ComponentRender & _claimCtx & {
	definition: "kuberay/v1alpha1/ray-cluster"
	parameter: volumes: [{name: "shared", mountPath: "/shared", newClaim: {name: "shared", size: "50Gi", accessMode: "ReadWriteMany", storageClass: "nfs"}}]
	expect: outputs: "claim-shared": {
		spec: {
			accessModes: ["ReadWriteMany"] @exact()
			storageClassName: "nfs"
			resources: requests: storage: "50Gi"
		} @exact()
	}
}

"no newClaim, no claim made": test.#ComponentRender & _claimCtx & {
	definition: "kuberay/v1alpha1/ray-cluster"
	parameter: volumes: [{name: "data", mountPath: "/data", claim: "training-data"}]
	expect: {
		outputs: {} @exact()
	}
}

"refuses two volumes making one claim": test.#ComponentRender & _claimCtx & {
	definition: "kuberay/v1alpha1/ray-job"
	parameter: {entrypoint: "python x.py", cluster: volumes: [
		{name: "a", mountPath: "/a", newClaim: {name: "models", size: "1Gi"}},
		{name: "b", mountPath: "/b", newClaim: {name: "models", size: "1Gi"}},
	]}
	expect: error: =~"cluster.volumes a and b both make claim models: make it in one and name it with claim in the other"
}

"refuses a volume with both a claim and a newClaim": test.#ComponentRender & _claimCtx & {
	definition: "kuberay/v1alpha1/ray-cluster"
	parameter: volumes: [{name: "data", mountPath: "/data", claim: "a", newClaim: {name: "b", size: "1Gi"}}]
	expect: error: =~"volumes data: give one of claim, newClaim, configMap or secret"
}

"refuses a newClaim with no size": test.#ComponentRender & _claimCtx & {
	definition: "kuberay/v1alpha1/ray-cluster"
	parameter: volumes: [{name: "data", mountPath: "/data", newClaim: name: "data"}]
	expect: error: =~"claim-data.*storage: incomplete"
}
