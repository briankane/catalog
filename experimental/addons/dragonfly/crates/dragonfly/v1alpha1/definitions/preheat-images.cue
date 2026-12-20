import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"list"
	"regexp"
	"strconv"
	"strings"
)

"preheat-images": {
	type:        "trait"
	alias:       "Dragonfly Preheat Images"
	description: "Preheats the component's container images onto Dragonfly's seed peers (or every peer) before KubeVela applies the component, so its pods start from peers rather than the registry. A Job in the Application's namespace runs first, signed in with the token in the Secret dragonfly-preheat there."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		// The Job runs, and must succeed, before the component is applied.
		stage: "PreDispatch"
		status: {
			healthPolicy: #"""
				$j: *context.outputs.preheat | {}
				isHealth: (*$j.status.succeeded | 0) > 0
				"""#
			customStatus: #"""
				$j: *context.outputs.preheat | {}
				$failed: [for c in *$j.status.conditions | [] if c.type == "Failed" if c.status == "True" {c}]
				$name: *$j.metadata.name | "preheat"
				$ns: *$j.metadata.namespace | ""
				message: [
					if len($failed) > 0 {"Preheating failed (\(*$failed[0].reason | "Failed")): kubectl -n \($ns) logs job/\($name). A Job that never starts lacks the Secret dragonfly-preheat in \($ns)"},
					if (*$j.status.succeeded | 0) > 0 {"Images preheated to \(parameter.scope)"},
					"Preheating the images to \(parameter.scope)",
				][0]
				"""#
			details: #"""
				job: *context.outputs.preheat.metadata.name | ""
				scope: parameter.scope
				"""#
		}
	}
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
	// The pod template, where each workload kind keeps it, and every image in it.
	let Cron = context.output.kind == "CronJob"
	let Spec = [if Cron {context.output.spec.jobTemplate.spec.template.spec}, context.output.spec.template.spec][0]
	let All = [for c in list.Concat([[if Spec.initContainers != _|_ for c in Spec.initContainers {c}], Spec.containers]) {c.image}]
	let Images = [for i, x in All if !list.Contains(list.Slice(All, 0, i), x) {x}]
	let Bodies = [for i in Images {
		type: "preheat"
		args: {
			type:  "image"
			url:   (#Manifest & {image: i}).url
			scope: Scope
			if parameter.platform != _|_ {platform: parameter.platform}
		}
	}]
	let Timeout = (#Seconds & {in: parameter.timeout}).out
	// Named for what it preheats: other images are another Job, and the one before goes with the old revision.
	let Hash = strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal({images: Images, scope: Scope, timeout: Timeout, platform: *parameter.platform | ""}))), 0, 10)

	outputs: preheat: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: {
			name: "\(context.name)-preheat-\(Hash)"
			labels: "dragonfly.oam.dev/preheat": "true"
			// Deleting a Job orphans its pods unless told otherwise.
			finalizers: ["foregroundDeletion"]
		}
		spec: {
			backoffLimit:          2
			activeDeadlineSeconds: Timeout + 60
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
		// +usage=Which peers fetch the images: all-seed-peers (the default), single-seed-peer, or all-peers, every node's client
		// +ui:label=Scope
		// +ui:optionLabel=all-seed-peers:Every seed peer
		// +ui:optionLabel=single-seed-peer:One seed peer
		// +ui:optionLabel=all-peers:Every node
		scope: *"all-seed-peers" | "single-seed-peer" | "all-peers"
		// +usage=The platform of multi-platform images to preheat, such as linux/arm64. Default: the manager's
		// +ui:label=Platform
		// +ui:placeholder=linux/amd64
		platform?: =~"^[a-z0-9]+/[a-z0-9]+(/[a-z0-9]+)?$"
		// +usage=How long the component waits for the preheat, such as 30m. Default: 30m
		// +ui:label=Timeout
		// +ui:type=Duration
		timeout: *"30m" | =~"^([0-9]+(h|m|s))+$"
	}
}
