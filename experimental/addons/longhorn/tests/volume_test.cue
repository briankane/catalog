import "vela/test"

_vol: {
	definition: "longhorn/v1alpha1/volume"
	context: {name: "web", appName: "shop", namespace: "shop", appNamespace: "shop"}
	_workload: *_deploy | {...}
	workload: _workload
}

_deploy: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "web"
	spec: template: spec: containers: [{name: "web", image: "nginx:1.29"}]
}

"makes a 10Gi ReadWriteOnce claim on a Longhorn class and mounts it into the first container": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "web-data", mountPath: "/data", storageClass: "longhorn"}]
	expect: {
		outputs: "pvc-web-data": {
			apiVersion: "v1"
			kind:       "PersistentVolumeClaim"
			metadata: {name: "web-data", labels?: "recurring-job.longhorn.io/source"?: _|_}
			spec: {
				accessModes: ["ReadWriteOnce"]
				volumeMode:       "Filesystem"
				storageClassName: "longhorn"
				resources: requests: storage: "10Gi"
				dataSource?: _|_
			} @exact()
		}
		output: spec: template: spec: {
			volumes: [{
				name: "pvc-web-data"
				persistentVolumeClaim: {claimName: "web-data"} @exact()
			}] @exact()
			containers: [{
				name: "web"
				volumeMounts: [{name: "pvc-web-data", mountPath: "/data"}] @exact()
			}]
		}
	}
}

"shares a ReadWriteMany claim between replicas": test.#TraitRender & _vol & {
	_workload: _deploy & {spec: replicas: 3}
	parameter: volumes: [{name: "uploads", mountPath: "/uploads", storageClass: "longhorn", size: "50Gi", accessMode: "ReadWriteMany"}]
	expect: outputs: "pvc-uploads": spec: {accessModes: ["ReadWriteMany"], resources: requests: storage: "50Gi"}
}

"restores from a VolumeSnapshot": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "web-data", mountPath: "/data", storageClass: "longhorn", restoreFrom: snapshot: "web-data-20261219"}]
	expect: outputs: "pvc-web-data": spec: dataSource: {apiGroup: "snapshot.storage.k8s.io", kind: "VolumeSnapshot", name: "web-data-20261219"} @exact()
}

"copies another claim": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "web-copy", mountPath: "/data", storageClass: "longhorn", restoreFrom: claim: "web-data"}]
	expect: outputs: "pvc-web-copy": spec: dataSource: {kind: "PersistentVolumeClaim", name: "web-data"} @exact()
}

"labels a claim for recurring jobs and groups": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "web-data", mountPath: "/data", storageClass: "longhorn", recurringJobs: [{name: "nightly-backup"}, {name: "critical", group: true}]}]
	expect: outputs: "pvc-web-data": metadata: labels: {
		"recurring-job.longhorn.io/source":         "enabled"
		"recurring-job.longhorn.io/nightly-backup": "enabled"
		"recurring-job-group.longhorn.io/critical": "enabled"
	}
}

"mounts read-only at a sub path": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "config", mountPath: "/etc/app", storageClass: "longhorn", readOnly: true, subPath: "app"}]
	expect: output: spec: template: spec: {
		volumes: [{
			name: "pvc-config"
			persistentVolumeClaim: {claimName: "config", readOnly: true} @exact()
		}]
		containers: [{
			volumeMounts: [{name: "pvc-config", mountPath: "/etc/app", subPath: "app", readOnly: true}] @exact()
		}]
	}
}

"gives a Block volume as a device": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "raw", mountPath: "/dev/xvda", storageClass: "longhorn", volumeMode: "Block"}]
	expect: {
		outputs: "pvc-raw": spec: volumeMode: "Block"
		output: spec: template: spec: containers: [{
			volumeDevices: [{name: "pvc-raw", devicePath: "/dev/xvda"}] @exact()
			volumeMounts: [] @exact()
		}]
	}
}

"keeps the container's own mounts and the pod's own volumes": test.#TraitRender & _vol & {
	_workload: _deploy & {spec: template: spec: {
		containers: [{name: "web", volumeMounts: [{name: "cache", mountPath: "/cache"}]}]
		volumes: [{name: "cache", emptyDir: {}}]
	}}
	parameter: volumes: [{name: "web-data", mountPath: "/data", storageClass: "longhorn"}]
	expect: output: spec: template: spec: {
		volumes: [{name: "cache"}, {name: "pvc-web-data"}] @exact()
		containers: [{volumeMounts: [{name: "cache"}, {name: "pvc-web-data"}] @exact()}]
	}
}

"refuses ReadWriteOnce on more than one replica": test.#TraitRender & _vol & {
	_workload: _deploy & {spec: replicas: 2}
	parameter: volumes: [{name: "web-data", mountPath: "/data", storageClass: "longhorn"}]
	expect: error: =~"volume web-data is ReadWriteOnce, which one node mounts at a time, and the Deployment runs 2 replicas"
}

"refuses a volume listed twice": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "a", mountPath: "/a", storageClass: "longhorn"}, {name: "a", mountPath: "/b", storageClass: "longhorn"}]
	expect: error: =~"volumes lists a twice"
}

"refuses two volumes at one path": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "a", mountPath: "/data", storageClass: "longhorn"}, {name: "b", mountPath: "/data", storageClass: "longhorn"}]
	expect: error: =~"volumes a and b both mount at /data"
}

"refuses restoring from both a snapshot and a claim": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "a", mountPath: "/a", storageClass: "longhorn", restoreFrom: {snapshot: "s", claim: "c"}}]
	expect: error: =~"restores from both a snapshot and a claim"
}

"refuses restoreFrom with nothing to restore": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "a", mountPath: "/a", storageClass: "longhorn", restoreFrom: {}}]
	expect: error: =~"sets restoreFrom without a snapshot or a claim"
}

"refuses a sub path on a Block device": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "a", mountPath: "/dev/a", storageClass: "longhorn", volumeMode: "Block", subPath: "x"}]
	expect: error: =~"is a Block device, which has no subPath"
}

"refuses no volumes": test.#TraitRender & _vol & {
	parameter: volumes: []
	expect: error: _
}

"refuses a relative mount path": test.#TraitRender & _vol & {
	parameter: volumes: [{name: "a", mountPath: "data", storageClass: "longhorn"}]
	expect: error: _
}

"healthy once every claim is bound": test.#TraitStatus & _vol & {
	parameter: volumes: [{name: "a", mountPath: "/a", storageClass: "longhorn"}, {name: "b", mountPath: "/b", storageClass: "longhorn"}]
	observed: outputs: {
		"pvc-a": {metadata: name: "a", status: phase: "Bound"}
		"pvc-b": {metadata: name: "b", status: phase: "Bound"}
	}
	expect: {
		healthy: true
		message: "Bound: 2 Longhorn claims"
		details: {claims: "2", bound: "2"}
	}
}

"waits for a claim still pending": test.#TraitStatus & _vol & {
	parameter: volumes: [{name: "a", mountPath: "/a", storageClass: "longhorn"}, {name: "b", mountPath: "/b", storageClass: "longhorn"}]
	observed: outputs: {
		"pvc-a": {metadata: name: "a", status: phase: "Bound"}
		"pvc-b": {metadata: name: "b", status: phase: "Pending"}
	}
	expect: {
		healthy: false
		message: "Waiting for 1 of 2 claims to be bound, first b (Pending)"
		details: {claims: "2", bound: "1"}
	}
}
