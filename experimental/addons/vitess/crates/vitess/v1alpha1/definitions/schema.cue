import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

schema: {
	type:        "workflow-step"
	alias:       "Vitess Schema"
	description: "Applies SQL DDL to a keyspace of a Vitess cluster, as online schema changes by default, which take no table lock, and waits for each to finish; and applies its VSchema, which says how its tables shard. Runs vtctldclient in a Job beside the cluster."
}

template: {
	let NS = [if parameter.namespace != _|_ {parameter.namespace}, context.namespace][0]
	let JobName = "\(parameter.cluster)-schema-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(NS)/\(parameter.cluster)/\(context.stepSessionID)")), 0, 10))"
	let What = "Schema change on \(parameter.keyspace)"
	let Blocked = ""

	// Steps take no errs, so a parameter they refuse fails the step.
	let Invalid = [if parameter.sql == _|_ && parameter.vschema == _|_ {"schema needs sql, vschema or both"}]
	let Env = [
		{name: "KEYSPACE", value: parameter.keyspace},
		{name: "STRATEGY", value: parameter.strategy},
		if parameter.sql != _|_ {{name: "SQL", value: parameter.sql}},
		if parameter.vschema != _|_ {{name: "VSCHEMA", value: json.Marshal(parameter.vschema)}},
	]

	// vtctldclient's --sql splits on semicolons; each online DDL migration gets an id, waited on by OnlineDDL show.
	let Script = """
		set -eu
		V="/vt/bin/vtctldclient --server $SERVER"
		say() { printf '%s' "$1" >/dev/termination-log; }
		if [ -n "${VSCHEMA:-}" ]; then
			printf '%s' "$VSCHEMA" >/tmp/vschema.json
			$V ApplyVSchema --vschema-file /tmp/vschema.json "$KEYSPACE" >/tmp/out 2>&1 || { say "ApplyVSchema: $(tail -c 2000 /tmp/out)"; exit 1; }
		fi
		n=0
		if [ -n "${SQL:-}" ]; then
			$V ApplySchema --ddl-strategy "$STRATEGY" --sql "$SQL" "$KEYSPACE" >/tmp/ids 2>/tmp/out || { say "ApplySchema: $(tail -c 2000 /tmp/out)"; exit 1; }
			if [ "$STRATEGY" = vitess ]; then
				for id in $(grep -oE '[0-9a-f]{8}_[0-9a-f]{4}_[0-9a-f]{4}_[0-9a-f]{4}_[0-9a-f]{12}' /tmp/ids); do
					while :; do
						$V OnlineDDL show "$KEYSPACE" "$id" --json >/tmp/show 2>/tmp/out || { say "OnlineDDL show $id: $(tail -c 2000 /tmp/out)"; exit 1; }
						s=$(grep -ioE '"(migration_)?status": *"[a-z_]+"' /tmp/show | head -1 | sed -E 's/.*"([A-Za-z_]+)"$/\\1/' | tr 'A-Z' 'a-z')
						case "$s" in
						complete) break ;;
						failed | cancelled)
							m=$(grep -oE '"message": *"[^"]*"' /tmp/show | head -1 | sed -E 's/^"message": *"(.*)"$/\\1/')
							say "migration $id $s: $m"
							exit 1
							;;
						esac
						sleep 5
					done
					n=$((n + 1))
				done
			fi
		fi
		say "applied$([ -n "${VSCHEMA:-}" ] && echo ' the VSchema')$([ "$n" -gt 0 ] && echo ", $n online DDL migrations complete")"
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
		// +usage=The keyspace to change
		// +ui:label=Keyspace
		// +ui:placeholder=commerce
		keyspace: string
		// +usage=SQL DDL statements, separated by semicolons, such as CREATE TABLE or ALTER TABLE
		// +ui:label=SQL
		// +ui:type=TextArea
		sql?: string
		// +usage=vitess runs each statement as an online schema change, copying the table in the background with no lock, and waits for it; direct runs it on each shard's primary at once, locking the table as MySQL does. Default: vitess
		// +ui:label=Strategy
		// +ui:optionLabel=vitess:Online (vitess)
		// +ui:optionLabel=direct:Direct
		strategy: *"vitess" | "direct"
		// +usage=The keyspace's VSchema, as Vitess's JSON: sharded, vindexes and tables
		// +ui:label=VSchema
		// +ui:type=YAML
		vschema?: {...}
		// +usage=How long the Job may run, such as 30m. Default: 30m
		// +ui:advanced
		// +ui:label=Timeout
		// +ui:type=Duration
		timeout: *"30m" | =~"^[0-9]+(s|m|h)$"
		// +usage=The cluster's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: string
	}
}
