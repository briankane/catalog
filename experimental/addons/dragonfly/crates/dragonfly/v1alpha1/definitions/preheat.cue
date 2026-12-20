import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"list"
	"regexp"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

preheat: {
	type:        "workflow-step"
	alias:       "Dragonfly Preheat"
	description: "Fetches images or files onto Dragonfly's seed peers (or every peer) ahead of the pods that need them, through the manager's open API, and waits until they are there. Runs a Job in the Application's namespace that signs in with the token in the Secret dragonfly-preheat there, which the addon writes into vela-system."
}

template: {
	// #Manifest is an image's manifest URL, as the manager's preheat takes it: docker.io's registry is Docker Hub's,
	// and its one-segment names are under library/.
	#Manifest: {
		image: string
		let First = strings.Split(image, "/")[0]
		let Registry = [if len(strings.Split(image, "/")) > 1 if First =~ "[.:]" || First == "localhost" {First}, "docker.io"][0]
		let Rest = [if Registry == First {strings.TrimPrefix(image, First+"/")}, image][0]
		let Named = strings.Split(Rest, "@")
		let Path = strings.Split(Named[0], "/")
		let Last = strings.Split(Path[len(Path)-1], ":")
		let Repo = strings.Join(list.Concat([list.Slice(Path, 0, len(Path)-1), [Last[0]]]), "/")
		let Ref = [if len(Named) > 1 {Named[1]}, if len(Last) > 1 {Last[1]}, "latest"][0]
		let Host = [if Registry == "docker.io" {"registry-1.docker.io"}, Registry][0]
		let Full = [if Registry == "docker.io" if !strings.Contains(Repo, "/") {"library/\(Repo)"}, Repo][0]
		url: "https://\(Host)/v2/\(Full)/manifests/\(Ref)"
	}
	// #Seconds reads a Go duration of hours, minutes and seconds.
	#Seconds: {
		in: string
		out: list.Sum([for m in regexp.FindAllSubmatch("([0-9]+)(h|m|s)", in, -1) {
			strconv.Atoi(m[1]) * {h: 3600, m: 60, s: 1}[m[2]]
		}])
	}
	let Scope = {"all-seed-peers": "all_seed_peers", "single-seed-peer": "single_seed_peer", "all-peers": "all_peers"}[parameter.scope]
	let Images = [if parameter.images != _|_ {parameter.images}, []][0]
	let Bodies = [
		for i in Images {
			type: "preheat"
			args: {
				type:  "image"
				url:   (#Manifest & {image: i}).url
				scope: Scope
				if parameter.platform != _|_ {platform: parameter.platform}
			}
		},
		if parameter.files != _|_ for f in parameter.files {
			type: "preheat"
			args: {
				type: "file"
				url:  f.url
				scope: Scope
				if f.filteredQueryParams != _|_ {filtered_query_params: strings.Join(f.filteredQueryParams, "&")}
			}
		},
	]
	let Timeout = (#Seconds & {in: parameter.timeout}).out
	let Name = "preheat-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(context.namespace)/\(context.stepName)/\(context.stepSessionID)")), 0, 10))"

	// One Job per run of the step: it posts a preheat job per image, and one for the files, then polls each.
	apply: kube.#Apply & {$params: value: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: {
			name:      Name
			namespace: context.namespace
			labels: "dragonfly.oam.dev/preheat": "true"
			// What it preheats, as given: also what makes an invalid parameter fail the step, which the guarded reads
			// above would otherwise skip.
			annotations: "dragonfly.oam.dev/request": json.Marshal(parameter)
		}
		spec: {
			backoffLimit:            2
			activeDeadlineSeconds:   Timeout + 60
			ttlSecondsAfterFinished: 3600
			template: {
				metadata: labels: "dragonfly.oam.dev/preheat": "true"
				spec: {
					restartPolicy: "Never"
					securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
					containers: [{
						name:  "preheat"
						image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
						command: ["sh", "-c", #Script]
						env: [
							{name: "MANAGER", value: "http://dragonfly-manager.dragonfly-system.svc:8080"},
							{name: "BODIES", value: strings.Join([for b in Bodies {json.Marshal(b)}], "\n")},
							{name: "TIMEOUT", value: "\(Timeout)"},
							{name: "AUTH", valueFrom: secretKeyRef: {name: "dragonfly-preheat", key: "authorization"}},
						]
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
						volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
					}]
					volumes: [{name: "tmp", emptyDir: {}}]
				}
			}
		}
	}}
	_j: *apply.$returns.value | {}
	_succeeded: *_j.status.succeeded | 0
	_failed: [for c in *_j.status.conditions | [] if c.type == "Failed" if c.status == "True" {c}]
	_what: [if len(Images) > 0 {strings.Join(Images, ", ")}, "\(len(Bodies)) files"][0]
	_outcome: [
		if len(Bodies) == 0 {fail: "preheat needs images or files to fetch"},
		if apply.$returns.err != _|_ {fail: "can't make the preheat Job \(context.namespace)/\(Name): \(apply.$returns.err)"},
		if len(_failed) > 0 {fail: "Preheating \(_what) failed (\(*_failed[0].reason | "Failed")): kubectl -n \(context.namespace) logs job/\(Name). A Job that never starts lacks the Secret dragonfly-preheat in \(context.namespace)"},
		if _succeeded > 0 {done: "Preheated \(_what) to \(parameter.scope) (Job \(Name))"},
		{wait: "Preheating \(_what) to \(parameter.scope) (Job \(Name))"},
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

	#Script: """
		set -euo pipefail
		# A NetworkPolicy controller can admit a new pod's address a moment after it starts: retry refused calls.
		call() { curl -fsS --retry 30 --retry-delay 2 --retry-connrefused -H "Authorization: $AUTH" "$@"; }
		printf '%s\\n' "$BODIES" >/tmp/bodies
		: >/tmp/ids
		while IFS= read -r body; do
			id=$(call -X POST "$MANAGER/oapi/v1/jobs" -H 'Content-Type: application/json' -d "$body" | jq -r .id)
			[ -n "$id" ] && [ "$id" != null ] || { echo "the manager made no preheat job for $(printf '%s' "$body" | jq -c .args)"; exit 1; }
			echo "preheat job $id: $(printf '%s' "$body" | jq -c .args)"
			echo "$id" >>/tmp/ids
		done </tmp/bodies
		deadline=$(($(date +%s) + TIMEOUT))
		while read -r id; do
			while :; do
				job=$(call "$MANAGER/oapi/v1/jobs/$id")
				state=$(printf '%s' "$job" | jq -r .state)
				case $state in
				SUCCESS) echo "preheat job $id: done"; break ;;
				FAILURE) echo "preheat job $id failed: $(printf '%s' "$job" | jq -c .result)"; exit 1 ;;
				esac
				[ "$(date +%s)" -lt "$deadline" ] || { echo "preheat job $id: still $state after ${TIMEOUT}s"; exit 1; }
				sleep 5
			done
		done </tmp/ids
		"""

	parameter: {
		// +usage=Images to preheat, as a pod names them: nginx:1.27, ghcr.io/acme/api@sha256:... Each one's layers go to the peers scope names
		// +ui:label=Images
		// +ui:placeholder=ghcr.io/acme/api:1.4.0
		images?: [...=~"^[a-z0-9]([-a-z0-9._:/]*[a-z0-9])?(:[-_.a-zA-Z0-9]+)?(@sha256:[0-9a-f]{64})?$"]
		// +usage=Files to preheat, such as a model's weights a server downloads at start
		// +ui:label=Files
		files?: [...{
			// +usage=The file's URL, http or https, such as a Hugging Face or presigned S3 link
			// +ui:label=URL
			// +ui:placeholder=https://huggingface.co/acme/model/resolve/main/model.safetensors
			url: =~"^https?://[^\\s]+$"
			// +usage=Query parameters that change on every request, such as a presigned URL's signature, which peers then leave out when they compare URLs: X-Amz-Signature, X-Amz-Date
			// +ui:label=Filtered Query Params
			filteredQueryParams?: [...=~"^[-_.a-zA-Z0-9]+$"]
		}]
		// +usage=Which peers fetch them: all-seed-peers (the default), single-seed-peer, or all-peers, every node's client
		// +ui:label=Scope
		// +ui:optionLabel=all-seed-peers:Every seed peer
		// +ui:optionLabel=single-seed-peer:One seed peer
		// +ui:optionLabel=all-peers:Every node
		scope: *"all-seed-peers" | "single-seed-peer" | "all-peers"
		// +usage=The platform of a multi-platform image to preheat, such as linux/arm64. Default: the manager's
		// +ui:label=Platform
		// +ui:placeholder=linux/amd64
		platform?: =~"^[a-z0-9]+/[a-z0-9]+(/[a-z0-9]+)?$"
		// +usage=How long to wait for every preheat, such as 30m. Default: 30m
		// +ui:label=Timeout
		// +ui:type=Duration
		timeout: *"30m" | =~"^([0-9]+(h|m|s))+$"
	}
}
