import (
	"crypto/sha256"
	"encoding/hex"
	"list"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

backup: {
	type:        "workflow-step"
	alias:       "Back Up Vitess"
	description: "Backs up every shard of a keyspace, or of the whole Vitess cluster, now, to the cluster's backup location, and waits until each backup is done: before a schema change, say. The cluster needs backup set. Runs vtctldclient in a Job beside the cluster."
}

template: {
	let NS = [if parameter.namespace != _|_ {parameter.namespace}, context.namespace][0]
	let JobName = "\(parameter.cluster)-backup-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(NS)/\(parameter.cluster)/\(context.stepSessionID)")), 0, 10))"
	let What = "Backup of \([if parameter.keyspace != _|_ {parameter.keyspace}, parameter.cluster][0])"

	// The shards the operator runs for the cluster, or for its keyspace.
	shards: kube.#List & {$params: {
		resource: {apiVersion: "planetscale.com/v2", kind: "VitessShard"}
		filter: {
			namespace: NS
			matchingLabels: {
				"planetscale.com/cluster": parameter.cluster
				if parameter.keyspace != _|_ {"planetscale.com/keyspace": parameter.keyspace}
			}
		}
	}}
	_shards: list.SortStrings([for s in *shards.$returns.values.items | [] {"\(s.metadata.labels["planetscale.com/keyspace"])/\(s.spec.name)"}])
	_blocked: [
		if read.$returns.value != _|_ if _vc.spec.backup == _|_ {"VitessCluster \(NS)/\(parameter.cluster) has no backup location: set backup on its cluster component first"},
		if shards.$returns != _|_ if shards.$returns.err != _|_ {"can't list the shards of VitessCluster \(NS)/\(parameter.cluster): \(shards.$returns.err)"},
		if shards.$returns.values != _|_ if len(_shards) == 0 {"VitessCluster \(NS)/\(parameter.cluster) has no shards\([if parameter.keyspace != _|_ {" in keyspace \(parameter.keyspace)"}, ""][0]) to back up"},
		"",
	][0]
	let Invalid = []
	let Blocked = _blocked
	let Env = [
		{name: "SHARDS", value: strings.Join(_shards, " ")},
		{name: "ALLOW_PRIMARY", value: "\(parameter.allowPrimary)"},
	]
	let Script = """
		set -eu
		say() { printf '%s' "$1" >/dev/termination-log; }
		flags=""
		[ "$ALLOW_PRIMARY" = true ] && flags="--allow-primary"
		n=0
		for s in $SHARDS; do
			/vt/bin/vtctldclient --server "$SERVER" BackupShard $flags "$s" >/tmp/out 2>&1 || { say "BackupShard $s: $(tail -c 2000 /tmp/out)"; exit 1; }
			n=$((n + 1))
		done
		say "$n shards backed up: $SHARDS"
		"""

	// The cluster, read for its vtctld Service and image.
	read: kube.#Read & {$params: value: {apiVersion: "planetscale.com/v2", kind: "VitessCluster", metadata: {name: parameter.cluster, namespace: NS}}}
	_found: read.$returns.err == _|_
	_vc: *read.$returns.value | {}
	_server: *_vc.status.vitessDashboard.serviceName | ""
	_image:  *_vc.spec.images.vtctld | ""
	_start:  _found && len(Invalid) == 0 && Blocked == "" && _server != "" && _image != ""
	let Unit = {s: 1, m: 60, h: 3600}
	let Seconds = strconv.Atoi(strings.TrimRight(parameter.timeout, "smh")) * Unit[strings.SliceRunes(parameter.timeout, len(parameter.timeout)-1, len(parameter.timeout))]

	// One Job per run of the step, labelled so the cluster's NetworkPolicies let it reach vtctld. It reports its result
	// in its termination message, which the step reads from its pod.
	run: {
		if _start {
			job: kube.#Apply & {$params: value: {
				apiVersion: "batch/v1"
				kind:       "Job"
				metadata: {name: JobName, namespace: NS, labels: "vitess.oam.dev/step": parameter.cluster}
				spec: {
					backoffLimit:            0
					activeDeadlineSeconds:   Seconds
					ttlSecondsAfterFinished: 86400
					template: {
						metadata: labels: "vitess.oam.dev/step": parameter.cluster
						spec: {
							restartPolicy: "Never"
							// vtctldclient talks to vtctld alone, never to the API server.
							automountServiceAccountToken: false
							securityContext: {runAsNonRoot: true, runAsUser: 999, runAsGroup: 999, seccompProfile: type: "RuntimeDefault"}
							if _vc.spec.imagePullSecrets != _|_ {imagePullSecrets: _vc.spec.imagePullSecrets}
							containers: [{
								name:  "vtctldclient"
								image: _image
								command: ["/bin/sh", "-c", Script]
								env: [{name: "SERVER", value: "\(_server):15999"}, for e in Env {e}]
								terminationMessagePolicy: "FallbackToLogsOnError"
								resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "256Mi"}
								securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
								volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
							}]
							volumes: [{name: "tmp", emptyDir: {}}]
						}
					}
				}
			}}
			// The pod's termination message, once the Job has finished.
			if len(_conds) > 0 {
				pods: kube.#List & {$params: {
					resource: {apiVersion: "v1", kind: "Pod"}
					filter: {namespace: NS, matchingLabels: "job-name": JobName}
				}}
			}
		}
	}
	_conds: [for c in *run.job.$returns.value.status.conditions | [] if c.status == "True" {c}]
	_complete: len([for c in _conds if c.type == "Complete" {c}]) > 0
	_failed: [for c in _conds if c.type == "Failed" {c}]
	_said: [for p in *run.pods.$returns.values.items | [] for c in *p.status.containerStatuses | [] if c.state.terminated.message != _|_ {strings.TrimSpace(c.state.terminated.message)}]
	_result: [if len(_said) > 0 {_said[0]}, ""][0]

	_outcome: [
		if len(Invalid) > 0 {fail: Invalid[0]},
		if !_found {fail: "can't read VitessCluster \(NS)/\(parameter.cluster): \(read.$returns.err)"},
		if Blocked != "" {fail: Blocked},
		if _server == "" || _image == "" {wait: "Waiting for VitessCluster \(NS)/\(parameter.cluster) to report its vtctld"},
		if run.job.$returns.err != _|_ {fail: "can't start Job \(NS)/\(JobName): \(run.job.$returns.err)"},
		if len(_failed) > 0 if run.pods == _|_ || run.pods.$returns == _|_ {wait: "\(What): reading Job \(JobName)'s result"},
		if len(_failed) > 0 {fail: "\(What) failed: \([if _result != "" {_result}, if _failed[0].message != _|_ {_failed[0].message}, "see kubectl -n \(NS) logs job/\(JobName)"][0])"},
		if !_complete {wait: "\(What): running in Job \(JobName)"},
		if run.pods == _|_ || run.pods.$returns == _|_ {wait: "\(What): reading Job \(JobName)'s result"},
		{done: "\(What): \([if _result != "" {_result}, "done"][0])"},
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
		// +usage=The Vitess cluster: the cluster component's name, with backup set
		// +ui:label=Cluster
		cluster: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The keyspace to back up. Default: every keyspace
		// +ui:label=Keyspace
		keyspace?: string
		// +usage=Let a shard's primary take the backup where it has no replica to. The primary serves no writes while it does
		// +ui:advanced
		// +ui:label=Allow Primary
		allowPrimary: *false | bool
		// +usage=How long the Job may run, such as 2h. Default: 1h
		// +ui:advanced
		// +ui:label=Timeout
		// +ui:type=Duration
		timeout: *"1h" | =~"^[0-9]+(s|m|h)$"
		// +usage=The cluster's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: string
	}
}
