import (
	"crypto/sha256"
	"encoding/hex"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

backup: {
	type:        "workflow-step"
	alias:       "Back Up MySQL"
	description: "Backs up a MySQL cluster now, to the bucket its component names, and waits until it is stored: before a migration or an upgrade, say. The cluster serves reads and writes throughout. Reports the backup's name, which the restore step takes."
}

template: {
	let NS = [if parameter.namespace != _|_ {parameter.namespace}, context.namespace][0]
	let Name = "\(parameter.cluster)-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(NS)/\(parameter.cluster)/\(context.stepSessionID)")), 0, 10))"
	let Unit = {s: 1, m: 60, h: 3600}
	let Seconds = strconv.Atoi(strings.TrimRight(parameter.timeout, "smh")) * Unit[strings.SliceRunes(parameter.timeout, len(parameter.timeout)-1, len(parameter.timeout))]

	// One backup per run of the step. It carries no finalizer, so deleting the object leaves the data in the bucket.
	apply: kube.#Apply & {$params: value: {
		apiVersion: "ps.percona.com/v1"
		kind:       "PerconaServerMySQLBackup"
		metadata: {name: Name, namespace: NS}
		spec: {
			clusterName: parameter.cluster
			storageName: "main"
			type:        "full"
			// A cluster that isn't ready, or another backup running, holds it until then.
			startingDeadlineSeconds: Seconds
		}
	}}
	_s: *apply.$returns.value.status | {}
	_state: [if (*_s.state | "") != "" {_s.state}, "Waiting to start"][0]
	_why: [if (*_s.stateDescription | "") != "" {_s.stateDescription}, "see kubectl -n \(NS) describe ps-backup \(Name)"][0]
	_outcome: [
		if apply.$returns.err != _|_ {fail: "can't make PerconaServerMySQLBackup \(NS)/\(Name): \(apply.$returns.err)"},
		if _state == "Error" && _why =~ "^main not found in spec" {fail: "\(parameter.cluster) has no bucket to back up to: set backup.s3 on its cluster component first"},
		if _state == "Error" || _state == "Failed" {fail: "Backup of \(parameter.cluster) failed: \(_why)"},
		if _state == "Succeeded" {done: "Backup of \(parameter.cluster) stored as \(Name) at \(*_s.destination | "its bucket")"},
		{wait: "Backup of \(parameter.cluster): \(_state) as \(Name)\([if (*_s.stateDescription | "") != "" {": \(_s.stateDescription)"}, ""][0])"},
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

	parameter: {
		// +usage=The MySQL cluster to back up: its component's name, with backup set
		// +ui:label=Cluster
		cluster: =~"^[a-z]([-a-z0-9]*[a-z0-9])?$"
		// +usage=How long to wait for the backup to start, while the cluster isn't ready or another backup runs. Default: 1h
		// +ui:advanced
		// +ui:label=Start Within
		// +ui:type=Duration
		timeout: *"1h" | =~"^[0-9]+(s|m|h)$"
		// +usage=The cluster's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
