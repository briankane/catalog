import (
	"vela/test"
	"crypto/sha256"
	"encoding/hex"
	"strings"
)

// The Rollout shop in prod as Argo Rollouts reports it, its generations caught up: a canary of four steps.
_rolloutObj: {
	_status: {...}
	// The API server sets generation 1 on create, whatever the object says.
	_generation: 1
	out: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "Rollout"
		metadata: {
			name:       "shop"
			namespace:  "prod"
			generation: _generation
			annotations: "rollout.argoproj.io/workload-generation": "5"
		}
		spec: {
			workloadRef: {apiVersion: "apps/v1", kind: "Deployment", name: "shop"}
			strategy: canary: steps: [{setWeight: 20}, {pause: {}}, {setWeight: 50}, {pause: duration: "1m"}]
		}
		status: {
			observedGeneration:         *"\(_generation)" | string
			workloadObservedGeneration: *"5" | string
			replicas:                   *5 | int
			updatedReplicas:            *1 | int
			readyReplicas:              *5 | int
			currentPodHash:             *"7f9c6b5d4" | string
			stableRS:                   *"6d4b9c8f7" | string
		} & _status
	}
}

_healthy: (_rolloutObj & {_status: {phase: "Healthy", currentStepIndex: 4, updatedReplicas: 5}}).out
_paused: (_rolloutObj & {_status: {phase: "Paused", message: "CanaryPauseStep", currentStepIndex: 1, pauseConditions: [{reason: "CanaryPauseStep", startTime: "2026-12-11T10:00:00Z"}]}}).out
_pausedLater: (_rolloutObj & {_status: {phase: "Paused", message: "CanaryPauseStep", currentStepIndex: 3, pauseConditions: [{reason: "CanaryPauseStep", startTime: "2026-12-11T10:05:00Z"}]}}).out
_progressing: (_rolloutObj & {_status: {phase: "Progressing", message: "more replicas need to be updated", currentStepIndex: 2}}).out
_degraded: (_rolloutObj & {_status: {phase: "Degraded", message: "RolloutAborted: Rollout aborted update to revision 3", currentStepIndex: 0, abort: true}}).out

// The Job a step runs kubectl-argo-rollouts in, named for the Rollout and the step's session, as the step names it.
_jobName: {
	_verb: string
	out:   "shop-\(_verb)-\(strings.SliceRunes(hex.Encode(sha256.Sum256("prod/shop/test-step-id")), 0, 10))"
}

_cliJob: {
	_verb: string
	_from: *"1" | string
	_status: {...}
	out: {
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: {
			name: (_jobName & {"_verb": _verb}).out
			namespace: "prod"
			annotations: "rollouts.oam.dev/from-step": _from
		}
		spec: {
			backoffLimit: 2
			template: spec: {
				restartPolicy: "Never"
				containers: [{name: "kubectl-argo-rollouts", image: "quay.io/argoproj/kubectl-argo-rollouts:v1.10.2"}]
			}
		}
		status: _status
	}
}

_cli: {
	crds: ["crds/argo-rollouts.yaml"]
	context: namespace: "prod"
}
_promote: _cli & {definition: "argo-rollouts/v1alpha1/promote"}
_abort: _cli & {definition: "argo-rollouts/v1alpha1/abort"}
_wait: _cli & {definition: "argo-rollouts/v1alpha1/wait"}

_promoteJob: (_jobName & {_verb: "promote"}).out
_abortJob: (_jobName & {_verb: "abort"}).out
_done: {succeeded: 1}
_failed: {failed: 3}

// promote

"promote: a paused canary gets a Job running kubectl argo rollouts promote, under a Role for that Rollout alone": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_paused]
	expect: {
		phase:   "running"
		message: "Promoting Rollout shop from step 2 of 4"
		resources: [{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: name: "shop-rollouts-cli"
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: name: "shop-rollouts-cli"
			rules: [{
				apiGroups: ["argoproj.io"]
				resources: ["rollouts", "rollouts/status"]
				resourceNames: ["shop"]
				verbs: ["get", "patch"]
			}] @exact()
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: name: "shop-rollouts-cli"
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "shop-rollouts-cli"}
			subjects: [{kind: "ServiceAccount", name: "shop-rollouts-cli", namespace: "prod"}]
		}, {
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {
				name: _promoteJob
				annotations: "rollouts.oam.dev/from-step": "1"
			}
			spec: {
				backoffLimit: 2
				template: spec: {
					serviceAccountName: "shop-rollouts-cli"
					restartPolicy:      "Never"
					securityContext: {runAsNonRoot: true, runAsUser: 999, seccompProfile: type: "RuntimeDefault"}
					containers: [{
						name:  "kubectl-argo-rollouts"
						image: =~"^quay.io/argoproj/kubectl-argo-rollouts:v1.10.2@sha256:[0-9a-f]{64}$"
						args: ["promote", "shop", "--namespace", "prod"] @exact()
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
					}]
				}
			}
		}]
	}
}

"promote: full skips the remaining steps": test.#WorkflowStepExec & _promote & {
	parameter: {component: "shop", full: true}
	resources: [_paused]
	expect: resources: [{
		apiVersion: "batch/v1"
		kind:       "Job"
		metadata: name: _promoteJob
		spec: template: spec: containers: [{args: ["promote", "shop", "--namespace", "prod", "--full"] @exact()}]
	}]
}

"promote: full promotes a Rollout that is still progressing": test.#WorkflowStepExec & _promote & {
	parameter: {component: "shop", full: true}
	resources: [_progressing]
	expect: {
		phase:   "running"
		message: "Promoting Rollout shop to the end from step 3 of 4"
		resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _promoteJob, spec: template: spec: containers: [{args: [_, _, _, _, "--full"]}]}]
	}
}

"promote: waits for a progressing canary to pause before promoting it": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_progressing]
	expect: {
		phase:   "running"
		message: "Waiting for Rollout shop to pause before promoting it: more replicas need to be updated"
		resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _promoteJob, spec?: _|_}]
	}
}

"promote: a healthy Rollout has nothing to promote, and gets no Job": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_healthy]
	expect: {
		phase:   "succeeded"
		message: "Rollout shop is healthy: nothing to promote"
		resources: [{apiVersion: "batch/v1", kind: "Job", metadata: name: _promoteJob, spec?: _|_}]
	}
}

"promote: fails on a degraded Rollout, saying why": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_degraded]
	expect: {phase: "failed", message: =~"Rollout shop is degraded: RolloutAborted: Rollout aborted update to revision 3"}
}

"promote: waits while the Job runs": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_paused, (_cliJob & {_verb: "promote"}).out]
	expect: {phase: "running", message: "Promoting Rollout shop: waiting for Job \(_promoteJob)"}
}

"promote: fails when the Job does, pointing at its logs": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_paused, (_cliJob & {_verb: "promote", _status: _failed}).out]
	expect: {phase: "failed", message: =~"kubectl argo rollouts promote failed on Rollout shop: its logs are on Job \(_promoteJob) in prod"}
}

"promote: after the Job, waits for the Rollout to move on from the step it paused at": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_paused, (_cliJob & {_verb: "promote", _status: _done}).out]
	expect: {phase: "running", message: "Waiting for Rollout shop to move on from step 2 of 4"}
}

"promote: done once the Rollout pauses at a later step": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_pausedLater, (_cliJob & {_verb: "promote", _status: _done}).out]
	expect: {phase: "succeeded", message: "Promoted Rollout shop: paused at step 4 of 4"}
}

"promote: done once the Rollout is healthy": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_healthy, (_cliJob & {_verb: "promote", _status: _done}).out]
	expect: {phase: "succeeded", message: "Promoted Rollout shop: healthy"}
}

"promote: full waits through a later pause, for healthy": test.#WorkflowStepExec & _promote & {
	parameter: {component: "shop", full: true}
	resources: [_pausedLater, (_cliJob & {_verb: "promote", _status: _done}).out]
	expect: {phase: "running", message: "Waiting for Rollout shop to be healthy: paused at step 4 of 4 (CanaryPauseStep)"}
}

"promote: fails if the Rollout degrades after it": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [_degraded, (_cliJob & {_verb: "promote", _status: _done}).out]
	expect: phase: "failed"
}

"promote: waits for Argo Rollouts to take up the latest change before reading the phase": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	resources: [(_rolloutObj & {_status: {phase: "Healthy", observedGeneration: "0"}}).out]
	expect: {phase: "running", message: "Waiting for Argo Rollouts to take up Rollout shop's latest change"}
}

"promote: waits for a Rollout that doesn't exist yet": test.#WorkflowStepExec & _promote & {
	parameter: component: "shop"
	expect: {phase: "running", message: "Waiting for Rollout shop in prod"}
}

"promote: reads and runs the Job on the cluster named, in the namespace given": test.#WorkflowStepExec & _promote & {
	parameter: {component: "shop", cluster: "prod-east", namespace: "shop"}
	mocks: "vela/kube": "#Read": {$returns: err: "not found"}
	expect: calls: "vela/kube": "#Read": [{$params: {cluster: "prod-east", value: {kind: "Rollout", metadata: {name: "shop", namespace: "shop"}}}}, ...]
}

"promote: refuses a component name that can't name a Rollout": test.#WorkflowStepExec & _promote & {
	parameter: component: "Shop_1"
	expect: error:        =~"Shop_1"
}

// abort

"abort: a paused canary gets a Job running kubectl argo rollouts abort": test.#WorkflowStepExec & _abort & {
	parameter: component: "shop"
	resources: [_paused]
	expect: {
		phase:   "running"
		message: "Aborting Rollout shop at step 2 of 4"
		resources: [{
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: name: _abortJob
			spec: template: spec: {
				serviceAccountName: "shop-rollouts-cli"
				containers: [{args: ["abort", "shop", "--namespace", "prod"] @exact()}]
			}
		}]
	}
}

"abort: a healthy Rollout has nothing to abort": test.#WorkflowStepExec & _abort & {
	parameter: component: "shop"
	resources: [_healthy]
	expect: {phase: "succeeded", message: "Rollout shop is healthy: nothing to abort"}
}

"abort: an aborted Rollout is done already": test.#WorkflowStepExec & _abort & {
	parameter: component: "shop"
	resources: [_degraded]
	expect: {phase: "succeeded", message: "Rollout shop is aborted: RolloutAborted: Rollout aborted update to revision 3"}
}

"abort: after the Job, waits for the Rollout to abort": test.#WorkflowStepExec & _abort & {
	parameter: component: "shop"
	resources: [_paused, (_cliJob & {_verb: "abort", _status: _done}).out]
	expect: {phase: "running", message: "Waiting for Rollout shop to abort"}
}

"abort: done once the Rollout is back on its stable pods": test.#WorkflowStepExec & _abort & {
	parameter: component: "shop"
	resources: [_degraded, (_cliJob & {_verb: "abort", _status: _done}).out]
	expect: {phase: "succeeded", message: "Aborted Rollout shop: back on 6d4b9c8f7"}
}

"abort: fails when the Job does": test.#WorkflowStepExec & _abort & {
	parameter: component: "shop"
	resources: [_paused, (_cliJob & {_verb: "abort", _status: _failed}).out]
	expect: {phase: "failed", message: =~"kubectl argo rollouts abort failed on Rollout shop"}
}

// wait

"wait: done once the Rollout is healthy": test.#WorkflowStepExec & _wait & {
	parameter: component: "shop"
	resources: [_healthy]
	expect: {
		phase:   "succeeded"
		message: "Rollout shop is healthy"
		calls: "vela/kube": "#Read": [{$params: value: {apiVersion: "argoproj.io/v1alpha1", kind: "Rollout", metadata: {name: "shop", namespace: "prod"}}}]
	}
}

"wait: a pause is not healthy, saying where it waits": test.#WorkflowStepExec & _wait & {
	parameter: component: "shop"
	resources: [_paused]
	expect: {phase: "running", message: "Waiting for Rollout shop to be healthy: paused at step 2 of 4 (CanaryPauseStep)"}
}

"wait: progressing is not healthy, with its message": test.#WorkflowStepExec & _wait & {
	parameter: component: "shop"
	resources: [_progressing]
	expect: {phase: "running", message: "Waiting for Rollout shop to be healthy: progressing at step 3 of 4: more replicas need to be updated"}
}

"wait: until Paused is done at a pause": test.#WorkflowStepExec & _wait & {
	parameter: {component: "shop", until: "Paused"}
	resources: [_paused]
	expect: {phase: "succeeded", message: "Rollout shop is paused at step 2 of 4 (CanaryPauseStep)"}
}

"wait: until Paused is done when it finished without one": test.#WorkflowStepExec & _wait & {
	parameter: {component: "shop", until: "Paused"}
	resources: [_healthy]
	expect: {phase: "succeeded", message: "Rollout shop is healthy"}
}

"wait: until Paused waits while it progresses": test.#WorkflowStepExec & _wait & {
	parameter: {component: "shop", until: "Paused"}
	resources: [_progressing]
	expect: {phase: "running", message: "Waiting for Rollout shop to pause: progressing at step 3 of 4: more replicas need to be updated"}
}

"wait: fails on degraded, saying why": test.#WorkflowStepExec & _wait & {
	parameter: component: "shop"
	resources: [_degraded]
	expect: {phase: "failed", message: =~"Rollout shop is degraded: RolloutAborted"}
}

"wait: never reads an old healthy from before the latest change": test.#WorkflowStepExec & _wait & {
	parameter: component: "shop"
	resources: [(_rolloutObj & {_status: {phase: "Healthy", workloadObservedGeneration: "4"}}).out]
	expect: {phase: "running", message: "Waiting for Argo Rollouts to take up Rollout shop's latest change"}
}

"wait: waits for a Rollout that doesn't exist yet": test.#WorkflowStepExec & _wait & {
	parameter: component: "shop"
	expect: {phase: "running", message: "Waiting for Rollout shop in prod"}
}
