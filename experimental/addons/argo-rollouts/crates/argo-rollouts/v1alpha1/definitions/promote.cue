import (
	"crypto/sha256"
	"encoding/hex"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

promote: {
	type:        "workflow-step"
	alias:       "Promote a Rollout"
	description: "Promotes an Argo Rollouts Rollout past the pause it waits at, or to the end with full, then waits until it pauses again further on or is healthy, failing the step if it degrades."
}

template: {
	_ns:   *parameter.namespace | context.namespace
	_name: "Rollout \(parameter.component)"
	_on: {if parameter.cluster != _|_ {cluster: parameter.cluster}}

	rollout: kube.#Read & {
		$params: _on & {value: {
			apiVersion: "argoproj.io/v1alpha1"
			kind:       "Rollout"
			metadata: {name: parameter.component, namespace: _ns}
		}}
	}

	_found: rollout.$returns.err == _|_
	_r: *rollout.$returns.value | {}
	_s: *_r.status | {}
	_phase: *_s.phase | ""
	// A phase from before the latest change to the Rollout or its Deployment is stale.
	_caughtUp: (*_s.observedGeneration | "") == "\(*_r.metadata.generation | 0)" && (*_r.metadata.annotations["rollout.argoproj.io/workload-generation"] | "") == (*_s.workloadObservedGeneration | "")
	_steps: *_r.spec.strategy.canary.steps | []
	_index: *_s.currentStepIndex | 0
	_atStep: {
		i: int
		out: [if len(_steps) > 0 {"step \(i+1) of \(len(_steps))"}, ""][0]
	}
	_at: (_atStep & {i: _index}).out
	_why: *_s.pauseConditions[0].reason | *_s.message | "paused"
	_msg: [if _s.message != _|_ if _s.message != "" {": \(_s.message)"}, ""][0]

	// kubectl argo rollouts runs in a Job, once per run of the step: the Job's name carries the step's session.
	_short: strings.SliceRunes(parameter.component, 0, [if len(parameter.component) > 40 {40}, len(parameter.component)][0])
	_jobName: "\(_short)-promote-\(strings.SliceRunes(hex.Encode(sha256.Sum256("\(_ns)/\(parameter.component)/\(context.stepSessionID)")), 0, 10))"
	_cli:     "\(parameter.component)-rollouts-cli"

	job: kube.#Read & {
		$params: _on & {value: {
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {name: _jobName, namespace: _ns}
		}}
	}
	_jobFound: job.$returns.err == _|_
	_js: *job.$returns.value.status | {}
	_jobDone: (*_js.succeeded | 0) > 0
	_jobFailed: (*_js.failed | 0) > 2 || len([for c in *_js.conditions | [] if c.type == "Failed" && c.status == "True" {c}]) > 0
	_from: *job.$returns.value.metadata.annotations["rollouts.oam.dev/from-step"] | "0"

	_args: ["promote", parameter.component, "--namespace", _ns, if parameter.full {"--full"}]
	_full: [if parameter.full {" to the end"}, ""][0]
	_fromAt: (_atStep & {i: strconv.Atoi(_from)}).out

	// Before the Job: promote a pause, or with full anything still going.
	_start: _found && _caughtUp && !_jobFound && (_phase == "Paused" || (parameter.full && _phase == "Progressing"))
	// What the Job may do: read and patch this one Rollout.
	if _start {run: {
		account: kube.#Apply & {$params: _on & {value: {
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: _cli, namespace: _ns}
		}}}
		role: kube.#Apply & {$params: _on & {value: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: _cli, namespace: _ns}
			rules: [{
				apiGroups: ["argoproj.io"]
				resources: ["rollouts", "rollouts/status"]
				resourceNames: [parameter.component]
				verbs: ["get", "patch"]
			}]
		}}}
		binding: kube.#Apply & {$params: _on & {value: {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: _cli, namespace: _ns}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: role.$returns.value.metadata.name}
			subjects: [{kind: "ServiceAccount", name: account.$returns.value.metadata.name, namespace: _ns}]
		}}}
		cli: kube.#Apply & {$params: _on & {value: {
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {
				name:      _jobName
				namespace: _ns
				labels: "rollouts.oam.dev/rollout":        parameter.component
				annotations: "rollouts.oam.dev/from-step": "\(_index)"
			}
			spec: {
				backoffLimit: 2
				template: {
					metadata: labels: "rollouts.oam.dev/rollout": parameter.component
					spec: {
						serviceAccountName: binding.$returns.value.subjects[0].name
						restartPolicy:      "Never"
						securityContext: {runAsNonRoot: true, runAsUser: 999, seccompProfile: type: "RuntimeDefault"}
						containers: [{
							name:  "kubectl-argo-rollouts"
							image: "quay.io/argoproj/kubectl-argo-rollouts:v1.10.2@sha256:800b189be3d9efedeb0fdc6d38169ec02198f51c71a6669c54dc97226d64ce2d"
							args:  _args
							env: [{name: "HOME", value: "/tmp"}]
							volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
							resources: requests: {cpu: "10m", memory: "32Mi"}
							securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
						}]
						volumes: [{name: "tmp", emptyDir: {}}]
					}
				}
			}
		}}}
	}}

	_outcome: [
		if !_found {wait: "Waiting for \(_name) in \(_ns)"},
		if !_caughtUp {wait: "Waiting for Argo Rollouts to take up \(_name)'s latest change"},
		if !_jobFound && _phase == "Degraded" {fail: "\(_name) is degraded\(_msg)"},
		if !_jobFound && _phase == "Healthy" {done: "\(_name) is healthy: nothing to promote"},
		if _start {wait: strings.TrimSpace("Promoting \(_name)\(_full) from \(_at)")},
		if !_jobFound {wait: "Waiting for \(_name) to pause before promoting it\(_msg)"},
		if _jobFailed {fail: "kubectl argo rollouts promote failed on \(_name): its logs are on Job \(_jobName) in \(_ns)"},
		if !_jobDone {wait: "Promoting \(_name): waiting for Job \(_jobName)"},
		if _phase == "Degraded" {fail: "\(_name) is degraded\(_msg)"},
		if _phase == "Healthy" {done: "Promoted \(_name): healthy"},
		if parameter.full {wait: "Waiting for \(_name) to be healthy: \(strings.ToLower(_phase)) at \(_at) (\(_why))"},
		if _phase == "Paused" && _index > strconv.Atoi(_from) {done: "Promoted \(_name): paused at \(_at)"},
		{wait: "Waiting for \(_name) to move on from \(_fromAt)"},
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
		// +usage=The Rollout to promote: the name of the component carrying the argo-rollouts/v1alpha1/rollout trait
		// +ui:label=Component
		// +ui:placeholder=shop
		component: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=Skip the remaining steps and analysis, straight to the new version everywhere, and wait for healthy
		// +ui:label=Full
		full: *false | bool
		// +usage=The Rollout's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The cluster the Rollout runs on, for an Application that deploys it to another. Default: the hub
		// +ui:advanced
		// +ui:label=Cluster
		// +ui:optionsFrom=clusters
		cluster?: string
	}
}
