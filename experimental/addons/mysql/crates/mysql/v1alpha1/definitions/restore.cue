import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/builtin"
	"vela/kube"
)

restore: {
	type:        "workflow-step"
	alias:       "Restore MySQL"
	description: "Puts a MySQL cluster back to a backup, in place, and waits until it serves again. The cluster is down while it runs, and everything written since the backup is lost, so confirm must repeat the cluster's name."
}

template: {
	let NS = [if parameter.namespace != _|_ {parameter.namespace}, context.namespace][0]
	let Name = "\(parameter.cluster)-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(NS)/\(parameter.cluster)/\(context.stepSessionID)")), 0, 10))"
	let Remote = parameter.from =~ "^s3://"
	let Confirmed = parameter.confirm == parameter.cluster

	// The cluster, for the bucket a destination is read from.
	read: kube.#Read & {$params: value: {apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQL", metadata: {name: parameter.cluster, namespace: NS}}}
	_read: read.$returns != _|_
	_found: [if read.$returns.value != _|_ {read.$returns.value}, {}][0]
	_storage: *_found.spec.backup.storages.main | {}
	_bucket: [if Remote {strings.Split(strings.TrimPrefix(parameter.from, "s3://"), "/")[0]}, ""][0]
	_blocked: [
		if !Confirmed {"confirm is \(parameter.confirm), not \(parameter.cluster): a restore stops the cluster and drops everything written since the backup, so confirm must repeat its name. Nothing was changed"},
		if _read if read.$returns.err != _|_ {"can't read PerconaServerMySQL \(NS)/\(parameter.cluster): \(read.$returns.err)"},
		if _read if _storage.s3 == _|_ {"\(parameter.cluster) has no bucket to restore from: set backup.s3 on its cluster component first"},
		if _read if Remote if _storage.s3.bucket != _bucket {"\(parameter.from) is in bucket \(_bucket), and \(parameter.cluster) reads backups from \(_storage.s3.bucket): point backup.s3 on its cluster component at that bucket first"},
		"",
	][0]

	// The restore as it stands, once an earlier pass made it.
	last: kube.#Read & {$params: value: {apiVersion: "ps.percona.com/v1", kind: "PerconaServerMySQLRestore", metadata: {name: Name, namespace: NS}}}
	_s: *last.$returns.value.status | {}
	_state: [if (*_s.state | "") != "" {_s.state}, "Waiting to start"][0]
	_said: [if (*_s.stateDescription | "") != "" {": \(_s.stateDescription)"}, ""][0]
	_finished: _state == "Succeeded" || _state == "Failed" || _state == "Error"

	// One restore per run of the step. KubeVela makes again, from what was last applied, any object of a step's that is
	// deleted while its Application is there, which would restore the live cluster a second time. So once it has
	// finished it is applied without its backup: the operator refuses such a restore before touching the cluster.
	run: {
		if _read if _blocked == "" if last.$returns != _|_ {
			apply: kube.#Apply & {$params: value: {
				apiVersion: "ps.percona.com/v1"
				kind:       "PerconaServerMySQLRestore"
				metadata: {name: Name, namespace: NS, annotations: "mysql.oam.dev/restored-from": parameter.from}
				spec: {
					clusterName: parameter.cluster
					if !_finished if !Remote {backupName: parameter.from}
					if !_finished if Remote {backupSource: {destination: parameter.from, storage: _storage}}
				}
			}}
		}
	}
	_applied: run.apply.$returns != _|_

	// The restore's Jobs mount the first member's volume, and a volume isn't deleted while a pod names it, finished or
	// not. A failed restore keeps its pods, for their logs.
	pods: {
		if _applied if run.apply.$returns.err == _|_ if _state == "Succeeded" {
			clear: kube.#Delete & {$params: {
				value: {apiVersion: "v1", kind: "Pod", metadata: namespace: NS}
				filter: {namespace: NS, matchingLabels: {"app.kubernetes.io/instance": Name, "app.kubernetes.io/part-of": "percona-server-restore"}}
			}}
		}
	}

	// The backup brought MySQL's users back as they were, and the operator's record says they match their Secrets as they
	// are: without the record, the operator makes each user again, with the password in its Secret.
	users: {
		if pods.clear != _|_ {
			forget: kube.#Delete & {$params: value: {apiVersion: "v1", kind: "Secret", metadata: {name: "\(parameter.cluster)-internal-custom-users", namespace: NS}}}
		}
	}
	// #Delete returns nothing but an error, so it is done once issued without one.
	_forgot: users.forget != _|_
	_kept: [if users.forget.$returns.err != _|_ if users.forget.$returns.err !~ "not found" {users.forget.$returns.err}, ""][0]
	_outcome: [
		if _blocked != "" {fail: _blocked},
		if run.apply.$returns.err != _|_ {fail: "can't make PerconaServerMySQLRestore \(NS)/\(Name): \(run.apply.$returns.err)"},
		// Error is refused before the cluster is touched; Failed is after it was stopped.
		if _applied if _state == "Error" {fail: "Restore of \(parameter.cluster) from \(parameter.from) refused, and nothing was changed\(_said)"},
		if _applied if _state == "Failed" {fail: "Restore of \(parameter.cluster) from \(parameter.from) failed, and the cluster is still stopped\(_said). See the logs of its Job: kubectl -n \(NS) logs job/xb-restore-\(Name)"},
		if _forgot if _kept != "" {fail: "\(parameter.cluster) is back to \(parameter.from), but its users may have the passwords they had then. Delete Secret \(NS)/\(parameter.cluster)-internal-custom-users to put that right: \(_kept)"},
		if _forgot {done: "\(parameter.cluster) is back to \(parameter.from)"},
		{wait: "Restore of \(parameter.cluster) from \(parameter.from): \(_state)\(_said)"},
	][0]

	if _outcome.fail != _|_ {
		failed: builtin.#Fail & {$params: message: _outcome.fail}
	}
	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _outcome.done != _|_
			if _outcome.wait != _|_ {message: _outcome.wait}
		}
	}
	if _outcome.done != _|_ {
		done: builtin.#Message & {$params: message: _outcome.done}
	}
	// A message of its own, after done's: one already given can't change in the same pass.
	if _outcome.done != _|_ if pods.clear.$returns.err != _|_ {
		held: builtin.#Message & {$params: message: "\(_outcome.done). The restore's finished pods hold its first volume, and couldn't be deleted: \(pods.clear.$returns.err)"}
	}

	parameter: {
		// +usage=The MySQL cluster to restore: its component's name. It is stopped, and its data replaced
		// +ui:label=Cluster
		cluster: =~"^[a-z]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The backup's name, as kubectl get ps-backup lists it, or where it is stored, such as s3://shop-backups/shop-db-2026-12-22-02:00:00-full, for one with no object left in this cluster
		// +ui:label=Backup
		// +ui:placeholder=cron-shop-db-main-20261222020000-1a2b3
		from: =~"^([a-z0-9]([-a-z0-9.]*[a-z0-9])?|s3://[^/\\s]+/\\S+)$"
		// +usage=Everything written since the backup is lost, and the cluster is down while it runs. Repeat its name to go ahead
		// +ui:label=Confirm Cluster Name
		confirm: string
		// +usage=The cluster's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
