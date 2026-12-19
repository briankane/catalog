import (
	"crypto/sha256"
	"encoding/hex"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

vreplication: {
	type:        "workflow-step"
	alias:       "Vitess VReplication"
	description: "Runs one phase of a Vitess MoveTables or Reshard workflow: create it and wait for the copy to catch up, switch traffic, reverse it, complete it or cancel it. Each phase is its own step, so a workflow can stop for approval between them. Runs vtctldclient in a Job beside the cluster."
}

template: {
	let NS = [if parameter.namespace != _|_ {parameter.namespace}, context.namespace][0]
	let JobName = "\(parameter.cluster)-vrepl-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(NS)/\(parameter.cluster)/\(context.stepSessionID)")), 0, 10))"
	let Command = {"move-tables": "MoveTables", reshard: "Reshard"}[parameter.type]
	let What = "\(Command) \(parameter.keyspace).\(parameter.workflow) \(parameter.action)"
	let Blocked = ""

	// Steps take no errs, so a parameter they refuse fails the step.
	let Invalid = [
		if parameter.type == "move-tables" && parameter.action == "create" && parameter.source == _|_ {"move-tables create needs source, the keyspace the tables move from"},
		if parameter.type == "reshard" && parameter.action == "create" && (parameter.sourceShards == _|_ || parameter.targetShards == _|_) {"reshard create needs sourceShards and targetShards, such as [\"-\"] and [\"-80\", \"80-\"]"},
		if parameter.type == "reshard" && (parameter.source != _|_ || parameter.tables != _|_) {"source and tables are for move-tables; a reshard moves every table of the keyspace"},
		if parameter.type == "move-tables" && (parameter.sourceShards != _|_ || parameter.targetShards != _|_) {"sourceShards and targetShards are for reshard"},
	]
	let Env = [
		{name: "COMMAND", value: Command},
		{name: "WORKFLOW", value: parameter.workflow},
		{name: "KEYSPACE", value: parameter.keyspace},
		{name: "ACTION", value: parameter.action},
		{name: "MAX_LAG", value: parameter.maxLag},
		{name: "CREATE_FLAGS", value: [if parameter.action == "create" {strings.Join([
			if parameter.type == "move-tables" if parameter.source != _|_ {"--source-keyspace=\(parameter.source)"},
			if parameter.type == "move-tables" && parameter.tables == _|_ {"--all-tables"},
			if parameter.type == "move-tables" && parameter.tables != _|_ {"--tables=\(strings.Join(parameter.tables, ","))"},
			if parameter.type == "reshard" if parameter.sourceShards != _|_ {"--source-shards=\(strings.Join(parameter.sourceShards, ","))"},
			if parameter.type == "reshard" if parameter.targetShards != _|_ {"--target-shards=\(strings.Join(parameter.targetShards, ","))"},
		], " ")
		}, ""][0]},
	]

	// create waits until every stream has copied its tables and runs, catching up; the other actions return when done.
	let Script = """
		set -eu
		W="/vt/bin/vtctldclient --server $SERVER $COMMAND --workflow $WORKFLOW --target-keyspace $KEYSPACE"
		say() { printf '%s' "$1" >/dev/termination-log; }
		# Its result is on stdout; stderr carries gRPC's retry warnings, kept for a failure.
		run() { $W "$@" >/tmp/out 2>/tmp/err || { say "$(cat /tmp/out /tmp/err | tail -c 2000)"; exit 1; }; }
		case "$ACTION" in
		create)
			run create $CREATE_FLAGS
			while :; do
				run status --format json
				if grep -qE '"(state|status)": *"Error"' /tmp/out; then
					say "a stream failed: $(grep -oE '"message": *"[^"]*"' /tmp/out | head -1)"
					exit 1
				fi
				if grep -qE '"(state|status)": *"Running"' /tmp/out && ! grep -qE '"(state|status)": *"(Copying|Init|Stopped)"' /tmp/out; then
					say "copied, and replicating"
					exit 0
				fi
				sleep 10
			done
			;;
		switch-traffic) run switchtraffic --max-replication-lag-allowed "$MAX_LAG" ;;
		reverse-traffic) run reversetraffic --max-replication-lag-allowed "$MAX_LAG" ;;
		complete) run complete ;;
		cancel) run cancel ;;
		esac
		say "$(tail -c 500 /tmp/out | tr '\\n' ' ')"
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
		// +usage=The Vitess cluster: the cluster component's name
		// +ui:label=Cluster
		cluster: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=move-tables moves tables from one keyspace to another; reshard splits or merges a keyspace's shards
		// +ui:label=Type
		// +ui:optionLabel=move-tables:Move tables
		// +ui:optionLabel=reshard:Reshard
		type: "move-tables" | "reshard"
		// +usage=The workflow's name, the same for each of its phases
		// +ui:label=Workflow
		// +ui:placeholder=commerce2customer
		workflow: =~"^[a-zA-Z0-9_]+$"
		// +usage=The keyspace the data moves to: for a reshard, the keyspace being resharded
		// +ui:label=Keyspace
		// +ui:placeholder=customer
		keyspace: string
		// +usage=The phase to run: create starts the copy and waits until it has caught up; switch-traffic sends reads and writes to the target; reverse-traffic sends them back; complete removes the source's copy, after switch-traffic; cancel drops the workflow before then
		// +ui:label=Action
		// +ui:optionLabel=create:Create
		// +ui:optionLabel=switch-traffic:Switch traffic
		// +ui:optionLabel=reverse-traffic:Reverse traffic
		// +ui:optionLabel=complete:Complete
		// +ui:optionLabel=cancel:Cancel
		action: "create" | "switch-traffic" | "reverse-traffic" | "complete" | "cancel"
		// +usage=For move-tables create: the keyspace the tables come from
		// +ui:label=Source Keyspace
		source?: string
		// +usage=For move-tables create: the tables to move. Default: all of them
		// +ui:label=Tables
		tables?: [...string]
		// +usage=For reshard create: the shards the data comes from, such as -
		// +ui:label=Source Shards
		sourceShards?: [...string] & [_, ...]
		// +usage=For reshard create: the shards it goes to, such as -80 and 80-
		// +ui:label=Target Shards
		targetShards?: [...string] & [_, ...]
		// +usage=For switch-traffic and reverse-traffic: refuse while the replication lag is above this. Default: 30s
		// +ui:label=Max Lag
		// +ui:type=Duration
		maxLag: *"30s" | =~"^[0-9]+(s|m)$"
		// +usage=How long the Job may run, such as 6h for a large copy. Default: 2h
		// +ui:advanced
		// +ui:label=Timeout
		// +ui:type=Duration
		timeout: *"2h" | =~"^[0-9]+(s|m|h)$"
		// +usage=The cluster's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: string
	}
}
