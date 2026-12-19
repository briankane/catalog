import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/test"
)

// The cluster orders in vitess, as the operator reports it once vtctld is up.
_vc: {
	_backup: *true | bool
	out: {
		apiVersion: "planetscale.com/v2"
		kind:       "VitessCluster"
		metadata: {name: "orders", namespace: "vitess"}
		spec: {
			images: vtctld: "vitess/lite:v24.0.6"
			imagePullSecrets: [{name: "mirror"}]
			if _backup {backup: location: volume: claim: "orders-backups"}
		}
		status: vitessDashboard: serviceName: "orders-vtctld-2a6c4ef0"
	}
}
_cluster: _vc.out
_starting: {apiVersion: "planetscale.com/v2", kind: "VitessCluster", metadata: {name: "orders", namespace: "vitess"}, spec: images: vtctld: "vitess/lite:v24.0.6"}

// A step's Job is named for the cluster and a hash of the step's session.
_job: {
	verb: string
	out:  "orders-\(verb)-\(strings.SliceRunes(hex.Encode(sha256.Sum256("vitess/orders/test-step-id")), 0, 10))"
}

_step: {
	crds: ["crds/vitess.yaml"]
	context: namespace: "vitess"
}
_schema: _step & {definition: "vitess/v1alpha1/schema"}
_vrepl: _step & {definition: "vitess/v1alpha1/vreplication"}
_backup: _step & {definition: "vitess/v1alpha1/backup"}

// What the Job's pod says once it is done, for the mocked runs.
_done: {
	_said: string
	mocks: "vela/kube": {
		"#Apply": {$params: value: kind: "Job", $returns: value: status: conditions: [{type: "Complete", status: "True"}]}
		"#List": {$params: resource: kind: "Pod", $returns: values: items: [{status: containerStatuses: [{state: terminated: message: _said}]}]}
	}
}
_failed: {
	_said: string
	mocks: "vela/kube": {
		"#Apply": {$params: value: kind: "Job", $returns: value: status: conditions: [{type: "Failed", status: "True", message: "Job has reached the specified backoff limit"}]}
		"#List": {$params: resource: kind: "Pod", $returns: values: items: [{status: containerStatuses: [{state: terminated: message: _said}]}]}
	}
}

// --- schema ---

"schema: runs vtctldclient against the cluster's vtctld, as a Job its NetworkPolicy lets in": test.#WorkflowStepExec & _schema & {
	parameter: {cluster: "orders", keyspace: "commerce", sql: "CREATE TABLE product (sku VARBINARY(128) PRIMARY KEY)", vschema: tables: product: {}}
	resources: [_cluster]
	expect: {
		phase:   "running"
		message: "Schema change on commerce: running in Job \((_job & {verb: "schema"}).out)"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {name: (_job & {verb: "schema"}).out, labels: "vitess.oam.dev/step": "orders"}
			spec: {
				backoffLimit:          0
				activeDeadlineSeconds: 1800
				template: {
					metadata: labels: "vitess.oam.dev/step": "orders"
					spec: {
						restartPolicy:                "Never"
						automountServiceAccountToken: false
						imagePullSecrets: [{name: "mirror"}]
						securityContext: {runAsNonRoot: true, runAsUser: 999}
						containers: [{
							name:  "vtctldclient"
							image: "vitess/lite:v24.0.6"
							command: ["/bin/sh", "-c", =~"ApplySchema --ddl-strategy \"\\$STRATEGY\""]
							env: [
								{name: "SERVER", value: "orders-vtctld-2a6c4ef0:15999"},
								{name: "KEYSPACE", value: "commerce"},
								{name: "STRATEGY", value: "vitess"},
								{name: "SQL", value: "CREATE TABLE product (sku VARBINARY(128) PRIMARY KEY)"},
								{name: "VSCHEMA", value: "{\"tables\":{\"product\":{}}}"},
							] @exact()
							securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
						}]
						serviceAccountName?: _|_
					}
				}
			}
		}]
	}
}

"schema: waits for the cluster's vtctld, starting nothing": test.#WorkflowStepExec & _schema & {
	parameter: {cluster: "orders", keyspace: "commerce", sql: "SELECT 1"}
	resources: [_starting]
	expect: {
		phase:   "running"
		message: "Waiting for VitessCluster vitess/orders to report its vtctld"
		calls: "vela/kube": "#Apply"?: _|_
	}
}

"schema: fails on a cluster that doesn't exist": test.#WorkflowStepExec & _schema & {
	parameter: {cluster: "nope", keyspace: "commerce", sql: "SELECT 1"}
	expect: {phase: "failed", message: =~"can't read VitessCluster vitess/nope"}
}

"schema: succeeds with what vtctldclient said": test.#WorkflowStepExec & _schema & (_done & {_said: "applied, 1 online DDL migrations complete"}) & {
	parameter: {cluster: "orders", keyspace: "commerce", sql: "ALTER TABLE product ADD COLUMN price INT"}
	resources: [_cluster]
	expect: {phase: "succeeded", message: "Schema change on commerce: applied, 1 online DDL migrations complete"}
}

"schema: fails with why the migration failed": test.#WorkflowStepExec & _schema & (_failed & {_said: "migration 9748c3b7_7fdb_11d7_8a19_9eb1a4f6a6a5 failed: Duplicate column name 'price'"}) & {
	parameter: {cluster: "orders", keyspace: "commerce", sql: "ALTER TABLE product ADD COLUMN price INT"}
	resources: [_cluster]
	expect: {phase: "failed", message: "Schema change on commerce failed: migration 9748c3b7_7fdb_11d7_8a19_9eb1a4f6a6a5 failed: Duplicate column name 'price'"}
}

"schema: needs sql or a vschema": test.#WorkflowStepExec & _schema & {
	parameter: {cluster: "orders", keyspace: "commerce"}
	resources: [_cluster]
	expect: {phase: "failed", calls: "vela/kube"?: _|_, message: =~"schema needs sql, vschema or both"}
}

"schema: applies DDL directly with the direct strategy, and a longer timeout": test.#WorkflowStepExec & _schema & {
	parameter: {cluster: "orders", keyspace: "commerce", sql: "SELECT 1", strategy: "direct", timeout: "2h"}
	resources: [_cluster]
	expect: resources: [{
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: name: (_job & {verb: "schema"}).out
		spec: {activeDeadlineSeconds: 7200, template: spec: containers: [{env: [_, _, {name: "STRATEGY", value: "direct"}, _]}]}
	}]
}

// --- vreplication ---

"vreplication: creates a MoveTables workflow of every table, from the source keyspace": test.#WorkflowStepExec & _vrepl & {
	parameter: {cluster: "orders", type: "move-tables", workflow: "commerce2customer", keyspace: "customer", action: "create", source: "commerce"}
	resources: [_cluster]
	expect: {
		phase:   "running"
		message: "MoveTables customer.commerce2customer create: running in Job \((_job & {verb: "vrepl"}).out)"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: name: (_job & {verb: "vrepl"}).out
			spec: {activeDeadlineSeconds: 7200, template: spec: containers: [{env: [
				{name: "SERVER"},
				{name: "COMMAND", value: "MoveTables"},
				{name: "WORKFLOW", value: "commerce2customer"},
				{name: "KEYSPACE", value: "customer"},
				{name: "ACTION", value: "create"},
				{name: "MAX_LAG", value: "30s"},
				{name: "CREATE_FLAGS", value: "--source-keyspace=commerce --all-tables"},
			] @exact()
			}]}
		}]
	}
}

"vreplication: moves the tables named": test.#WorkflowStepExec & _vrepl & {
	parameter: {cluster: "orders", type: "move-tables", workflow: "c2c", keyspace: "customer", action: "create", source: "commerce", tables: ["customer", "corder"]}
	resources: [_cluster]
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: (_job & {verb: "vrepl"}).out, spec: template: spec: containers: [{env: [_, _, _, _, _, _, {name: "CREATE_FLAGS", value: "--source-keyspace=commerce --tables=customer,corder"}]}]}]
}

"vreplication: creates a Reshard workflow from one shard to two": test.#WorkflowStepExec & _vrepl & {
	parameter: {cluster: "orders", type: "reshard", workflow: "cust2cust", keyspace: "customer", action: "create", sourceShards: ["-"], targetShards: ["-80", "80-"]}
	resources: [_cluster]
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: (_job & {verb: "vrepl"}).out, spec: template: spec: containers: [{env: [_, {name: "COMMAND", value: "Reshard"}, _, _, _, _, {name: "CREATE_FLAGS", value: "--source-shards=- --target-shards=-80,80-"}]}]}]
}

"vreplication: switches traffic, refusing above the lag allowed": test.#WorkflowStepExec & _vrepl & (_done & {_said: "SwitchTraffic was successful for workflow customer.cust2cust"}) & {
	parameter: {cluster: "orders", type: "reshard", workflow: "cust2cust", keyspace: "customer", action: "switch-traffic", maxLag: "10s"}
	resources: [_cluster]
	expect: {phase: "succeeded", message: "Reshard customer.cust2cust switch-traffic: SwitchTraffic was successful for workflow customer.cust2cust"}
}

"vreplication: fails with vtctldclient's error": test.#WorkflowStepExec & _vrepl & (_failed & {_said: "a stream failed: \"message\": \"Duplicate entry\""}) & {
	parameter: {cluster: "orders", type: "move-tables", workflow: "c2c", keyspace: "customer", action: "create", source: "commerce"}
	resources: [_cluster]
	expect: {phase: "failed", message: =~"^MoveTables customer.c2c create failed: a stream failed"}
}

"vreplication: move-tables create needs its source": test.#WorkflowStepExec & _vrepl & {
	parameter: {cluster: "orders", type: "move-tables", workflow: "c2c", keyspace: "customer", action: "create"}
	resources: [_cluster]
	expect: {phase: "failed", calls: "vela/kube"?: _|_, message: =~"move-tables create needs source"}
}

"vreplication: reshard create needs both shard lists": test.#WorkflowStepExec & _vrepl & {
	parameter: {cluster: "orders", type: "reshard", workflow: "c2c", keyspace: "customer", action: "create", sourceShards: ["-"]}
	resources: [_cluster]
	expect: {phase: "failed", calls: "vela/kube"?: _|_, message: =~"reshard create needs sourceShards and targetShards"}
}

"vreplication: refuses tables on a reshard": test.#WorkflowStepExec & _vrepl & {
	parameter: {cluster: "orders", type: "reshard", workflow: "c2c", keyspace: "customer", action: "complete", tables: ["t"]}
	resources: [_cluster]
	expect: {phase: "failed", calls: "vela/kube"?: _|_, message: =~"source and tables are for move-tables"}
}

// --- backup ---

_shard: {
	ks: string
	sh: string
	out: {
		apiVersion: "planetscale.com/v2"
		kind:       "VitessShard"
		metadata: {name: "orders-\(ks)-\(strings.Replace(sh, "-", "x", -1))", namespace: "vitess", labels: {"planetscale.com/cluster": "orders", "planetscale.com/keyspace": ks}}
		spec: name: sh
	}
}

"backup: backs up every shard of the cluster": test.#WorkflowStepExec & _backup & {
	parameter: cluster: "orders"
	resources: [_cluster, (_shard & {ks: "commerce", sh: "-"}).out, (_shard & {ks: "customer", sh: "-80"}).out, (_shard & {ks: "customer", sh: "80-"}).out]
	expect: {
		phase:   "running"
		message: "Backup of orders: running in Job \((_job & {verb: "backup"}).out)"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: name: (_job & {verb: "backup"}).out
			spec: {activeDeadlineSeconds: 3600, template: spec: containers: [{env: [_, {name: "SHARDS", value: "commerce/- customer/-80 customer/80-"}, {name: "ALLOW_PRIMARY", value: "false"}] @exact()}]}
		}]
	}
}

"backup: backs up one keyspace's shards": test.#WorkflowStepExec & _backup & {
	parameter: {cluster: "orders", keyspace: "customer", allowPrimary: true}
	resources: [_cluster, (_shard & {ks: "commerce", sh: "-"}).out, (_shard & {ks: "customer", sh: "-80"}).out]
	expect: {
		message: "Backup of customer: running in Job \((_job & {verb: "backup"}).out)"
		resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: (_job & {verb: "backup"}).out, spec: template: spec: containers: [{env: [_, {name: "SHARDS", value: "customer/-80"}, {name: "ALLOW_PRIMARY", value: "true"}]}]}]
	}
}

"backup: fails on a cluster with no backup location": test.#WorkflowStepExec & _backup & {
	parameter: cluster: "orders"
	resources: [(_vc & {_backup: false}).out, (_shard & {ks: "commerce", sh: "-"}).out]
	expect: {phase: "failed", message: "VitessCluster vitess/orders has no backup location: set backup on its cluster component first"}
}

"backup: fails on a keyspace with no shards": test.#WorkflowStepExec & _backup & {
	parameter: {cluster: "orders", keyspace: "billing"}
	resources: [_cluster, (_shard & {ks: "commerce", sh: "-"}).out]
	expect: {phase: "failed", message: "VitessCluster vitess/orders has no shards in keyspace billing to back up"}
}

"backup: succeeds with the shards it backed up": test.#WorkflowStepExec & _backup & (_done & {_said: "1 shards backed up: commerce/-"}) & {
	parameter: cluster: "orders"
	resources: [_cluster, (_shard & {ks: "commerce", sh: "-"}).out]
	expect: {phase: "succeeded", message: "Backup of orders: 1 shards backed up: commerce/-"}
}

"vreplication: a move-tables phase after create needs no source": test.#WorkflowStepExec & _vrepl & {
	parameter: {cluster: "orders", type: "move-tables", workflow: "c2c", keyspace: "customer", action: "switch-traffic"}
	resources: [_cluster]
	expect: resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: (_job & {verb: "vrepl"}).out, spec: template: spec: {
		automountServiceAccountToken: false
		containers: [{env: [_, _, _, _, {name: "ACTION", value: "switch-traffic"}, {name: "MAX_LAG", value: "30s"}, {name: "CREATE_FLAGS", value?: _|_}]}]
	}}]
}
