// This file sorts first on purpose: vela def test's render cases leak the kinds they output into client-go's global
// scheme, and a step case applying one of those kinds afterwards fails in the apply's strategic merge.
import "vela/test"

_step: {
	definition: "cloudnative-pg/v1alpha1/backup"
	crds: ["crds/backups.yaml"]
	context: {appName: "shop", namespace: "shop"}
}

// _backup is the Backup a run of the step asks for, as the operator reports it.
_backup: {
	_phase: *"" | string
	_error: *"" | string
	out: {
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "Backup"
		metadata: name: "orders-db-test-step-id"
		spec: {
			cluster: name: "orders-db"
			method: "plugin"
			pluginConfiguration: name: "barman-cloud.cloudnative-pg.io"
		}
		if _phase != "" {
			status: {
				phase: _phase
				if _error != "" {error: _error}
				if _phase == "completed" {stoppedAt: "2026-12-11T10:05:00Z", backupId: "20261211T100000"}
			}
		}
	}
}

"asks for a backup through the Barman Cloud Plugin and waits for it": test.#WorkflowStepExec & _step & {
	parameter: cluster: "orders-db"
	expect: {
		phase:   "running"
		message: "Waiting for backup orders-db-test-step-id of orders-db: pending"
		resources: [{
			apiVersion: "postgresql.cnpg.io/v1"
			kind:       "Backup"
			metadata: name: "orders-db-test-step-id"
			spec: {
				cluster: {name: "orders-db"} @exact()
				method: "plugin"
				pluginConfiguration: {name: "barman-cloud.cloudnative-pg.io"} @exact()
				target?: _|_
			} @exact()
		}]
	}
}

"keeps waiting while it runs": test.#WorkflowStepExec & _step & {
	parameter: cluster: "orders-db"
	resources: [(_backup & {_phase: "running"}).out]
	expect: {
		phase:   "running"
		message: "Waiting for backup orders-db-test-step-id of orders-db: running"
	}
}

"succeeds once it completes": test.#WorkflowStepExec & _step & {
	parameter: cluster: "orders-db"
	resources: [(_backup & {_phase: "completed"}).out]
	expect: phase: "succeeded"
}

"fails with the operator's error": test.#WorkflowStepExec & _step & {
	parameter: cluster: "orders-db"
	resources: [(_backup & {_phase: "failed", _error: "no plugin barman-cloud.cloudnative-pg.io in the cluster"}).out]
	expect: {
		phase:   "failed"
		message: =~"Backup orders-db-test-step-id of orders-db failed: no plugin barman-cloud\\.cloudnative-pg\\.io in the cluster"
	}
}

"fails while WAL archiving fails, which a backup can't finish without": test.#WorkflowStepExec & _step & {
	parameter: cluster: "orders-db"
	resources: [(_backup & {_phase: "walArchivingFailing"}).out]
	expect: {
		phase:   "failed"
		message: =~"Backup orders-db-test-step-id of orders-db failed: walArchivingFailing"
	}
}

"a named backup from the primary, in another namespace": test.#WorkflowStepExec & _step & {
	parameter: {cluster: "orders-db", name: "before-migration", namespace: "shop-data", target: "primary"}
	resources: [{apiVersion: "v1", kind: "ConfigMap", metadata: {name: "marker", namespace: "shop-data"}}]
	expect: resources: [{
		apiVersion: "postgresql.cnpg.io/v1"
		kind:       "Backup"
		metadata: {name: "before-migration", namespace: "shop-data"}
		spec: target: "primary"
	}]
}
