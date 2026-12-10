import (
	"vela/builtin"
	"vela/kube"
)

restore: {
	type:        "workflow-step"
	alias:       "Restore a SeaweedFS Store"
	description: "Loads a filer metadata snapshot into a SeaweedFS store, from a backup or a snapshot's place in a backup storage, and waits until it is loaded, failing the step if it fails. The metadata only: the volume data it points at must still be there."
}

template: {
	_name: *parameter.name | "\(parameter.cluster)-restore-\(context.stepSessionID)"
	_ns:   context.namespace
	// The operator refuses a restore naming both a backup and a snapshot, or neither. Both fail the closed
	// disjunction in the parameter, which then reads as neither.
	_sources: len([if parameter.from.backup != _|_ {1}]) + len([if parameter.from.snapshot != _|_ {1}])

	if _sources != 1 {
		from: builtin.#Fail & {$params: message: "Restore from exactly one of a backup or a snapshot"}
	}

	if _sources == 1 {
		apply: kube.#Apply & {
			$params: value: {
				apiVersion: "seaweed.seaweedfs.com/v1"
				kind:       "SeaweedRestore"
				metadata: {
					name:      _name
					namespace: _ns
				}
				spec: {
					clusterName: parameter.cluster
					if parameter.from.backup != _|_ {backupName: parameter.from.backup}
					if parameter.from.snapshot != _|_ {
						backupSource: {
							storageName: parameter.from.snapshot.storage
							metaPath:    parameter.from.snapshot.path
						}
					}
					filerPath: parameter.filerPath
				}
			}
		}

		_s: *apply.$returns.value.status | {}
		_complete: [for c in *_s.conditions | [] if c.type == "Complete" {c}]
		_unresolved: [for c in *_s.conditions | [] if c.type == "SourceResolved" if c.status == "False" if c.message != _|_ {": \(c.message)"}]
		_why: [for c in _complete if c.message != _|_ if c.message != "" {": \(c.message)"}, ""][0]

		if apply.$returns.err == _|_ if _s.phase != _|_ if _s.phase == "Failed" {
			failed: builtin.#Fail & {$params: message: "Restore \(_name) into \(parameter.cluster) failed\(_why)"}
		}

		_waiting: [
			if apply.$returns.err != _|_ {"Waiting to make restore \(_name): \(apply.$returns.err)"},
			for c in _complete if c.status == "True" {""},
			for m in _unresolved {"Waiting for restore \(_name) to find its snapshot\(m)"},
			if _s.phase != _|_ {"Waiting for restore \(_name) into \(parameter.cluster): \(_s.phase)"},
			"Waiting for the SeaweedFS operator to start restore \(_name)",
		][0]

		wait: builtin.#ConditionalWait & {
			$params: {
				continue: _waiting == ""
				if _waiting != "" {message: _waiting}
			}
		}
	}

	parameter: {
		// +usage=The store to restore into, made with seaweedfs/v1alpha1/cluster in the Application's namespace
		// +ui:label=Store
		// +ui:placeholder=files
		cluster: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The snapshot to load: a backup in the Application's namespace, or where a snapshot sits in one of the store's backup storages
		// +ui:oneOf
		// +ui:label=From
		from: close({
			// +usage=A SeaweedBackup in the Application's namespace, such as one the backup step made
			// +ui:label=Backup
			backup: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}) | close({
			// +usage=A snapshot by its place, for one whose SeaweedBackup is gone or another store took
			// +ui:label=Snapshot
			snapshot: {
				// +usage=The store's backup storage holding it, by name
				// +ui:label=Storage
				storage: string & =~"."
				// +usage=Its path from the storage's root
				// +ui:label=Path
				// +ui:placeholder=files/nightly-1/filer.meta.gz
				path: string & =~"."
			}
		})
		// +usage=The part of the filer to load the snapshot under
		// +ui:label=Path
		filerPath: *"/" | string & =~"^/"
		// +usage=The SeaweedRestore's name. Default: the store's name and the run's ID, a new one each run
		// +ui:advanced
		// +ui:label=Name
		name?: string & =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
	}
}
