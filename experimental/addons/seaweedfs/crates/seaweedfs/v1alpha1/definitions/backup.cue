import (
	"vela/builtin"
	"vela/kube"
)

backup: {
	type:        "workflow-step"
	alias:       "Back Up a SeaweedFS Store"
	description: "Snapshots a SeaweedFS store's filer metadata to one of its backup storages, and waits until the snapshot is done, failing the step if it fails. Each run of the step takes a new snapshot."
}

template: {
	_name: *parameter.name | "\(parameter.cluster)-\(context.stepSessionID)"
	_ns:   context.namespace

	apply: kube.#Apply & {
		$params: value: {
			apiVersion: "seaweed.seaweedfs.com/v1"
			kind:       "SeaweedBackup"
			metadata: {
				name:      _name
				namespace: _ns
			}
			spec: {
				clusterName:   parameter.cluster
				storageName:   parameter.storage
				filerPath:     parameter.filerPath
				reclaimPolicy: parameter.reclaimPolicy
			}
		}
	}

	_s: *apply.$returns.value.status | {}
	_complete: [for c in *_s.conditions | [] if c.type == "Complete" {c}]
	_why: [for c in _complete if c.message != _|_ if c.message != "" {": \(c.message)"}, ""][0]

	if apply.$returns.err == _|_ if _s.phase != _|_ if _s.phase == "Failed" {
		failed: builtin.#Fail & {$params: message: "Backup \(_name) of \(parameter.cluster) failed\(_why)"}
	}

	_waiting: [
		if apply.$returns.err != _|_ {"Waiting to make backup \(_name): \(apply.$returns.err)"},
		for c in _complete if c.status == "True" {""},
		if _s.phase != _|_ {"Waiting for backup \(_name) of \(parameter.cluster): \(_s.phase)"},
		"Waiting for the SeaweedFS operator to start backup \(_name)",
	][0]

	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}

	if _waiting == "" {
		done: builtin.#Message & {
			$params: message: [if _s.destination != _|_ {"Backed up to \(_s.destination)"}, "Backed up"][0]
		}
	}

	parameter: {
		// +usage=The store to back up, made with seaweedfs/v1alpha1/cluster in the Application's namespace
		// +ui:label=Store
		// +ui:placeholder=files
		cluster: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Where the snapshot goes: one of the store's backup storages, by name
		// +ui:label=Storage
		// +ui:placeholder=offsite
		storage: string & =~"."
		// +usage=The part of the filer to snapshot
		// +ui:label=Path
		filerPath: *"/" | string & =~"^/"
		// +usage=What happens to the snapshot when its SeaweedBackup is deleted: Retain keeps it, Delete removes it (a copy a data mirror already carried off stays)
		// +ui:label=Reclaim Policy
		reclaimPolicy: *"Retain" | "Delete"
		// +usage=The SeaweedBackup's name, for restoring from it later. Default: the store's name and the run's ID, a new one each run
		// +ui:advanced
		// +ui:label=Name
		name?: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
	}
}
