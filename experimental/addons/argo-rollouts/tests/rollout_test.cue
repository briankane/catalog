import "vela/test"

_ro: {
	definition: "../crates/argo-rollouts/v1alpha1/definitions/rollout"
	context: {name: "shop", namespace: "prod", appName: "shop"}
	// As webservice renders it: KubeVela names the Deployment after rendering.
	workload: {apiVersion: "apps/v1", kind: "Deployment", spec: template: metadata: labels: "app.oam.dev/component": "shop"}
}

_ref: {apiVersion: "apps/v1", kind: "Deployment", name: "shop", scaleDown: "progressively"}

"a canary Rollout taking over the component's Deployment, a fifth then half the pods, a minute each": test.#TraitRender & _ro & {
	expect: outputs: {
		rollout: {
			apiVersion: "argoproj.io/v1alpha1"
			kind:       "Rollout"
			metadata: name: "shop"
			spec: {
				replicas:    1
				workloadRef: _ref @exact()
				selector?:   _|_
				template?:   _|_
				strategy: {
					canary: {
						maxSurge:       "25%"
						maxUnavailable: 0
						steps: [{setWeight: 20}, {pause: duration: "1m"}, {setWeight: 50}, {pause: duration: "1m"}] @exact()
						analysis?:       _|_
						trafficRouting?: _|_
						stableService?:  _|_
						canaryService?:  _|_
					}
					blueGreen?: _|_
				}
				progressDeadlineSeconds?: _|_
				progressDeadlineAbort?:   _|_
				revisionHistoryLimit?:    _|_
			}
		}
		"canary-service"?:  _|_
		"preview-service"?: _|_
		route?:             _|_
		autoscaler?:        _|_
	}
}

"steps of each kind, and a pause with no duration waits for a promote": test.#TraitRender & _ro & {
	parameter: canary: steps: [
		{setWeight: 10},
		{pause: {}},
		{analysis: {templates: [{name: "success-rate"}, {name: "latency", clusterScoped: true}], args: [{name: "service", value: "shop"}]}},
		{setWeight: 100},
	]
	expect: outputs: rollout: spec: strategy: canary: {
		steps: [
			{setWeight: 10},
			{pause: {} @exact()},
			{analysis: {
				templates: [{templateName: "success-rate"}, {templateName: "latency", clusterScope: true}] @exact()
				args: [{name: "service", value: "shop"}] @exact()
			} @exact()
			},
			{setWeight: 100},
		] @exact()
	}
}

"an analysis step's argument can come from a Secret or the pod template hash": test.#TraitRender & _ro & {
	parameter: canary: steps: [{analysis: {
		templates: [{name: "web-check"}]
		args: [{name: "token", secret: {name: "probe-token", key: "token"}}, {name: "hash", podTemplateHash: "Latest"}]
	}}]
	expect: outputs: rollout: spec: strategy: canary: steps: [{analysis: {
		args: [
			{name: "token", value?: _|_, valueFrom: secretKeyRef: {name: "probe-token", key: "token"}},
			{name: "hash", valueFrom: podTemplateHashValue: "Latest"},
		] @exact()
	}}]
}

"background analysis runs from a step on for the whole canary": test.#TraitRender & _ro & {
	parameter: canary: analysis: {templates: [{name: "success-rate"}], startingStep: 1, args: [{name: "service", value: "shop"}]}
	expect: outputs: rollout: spec: strategy: canary: {
		analysis: {
			templates: [{templateName: "success-rate"}]
			startingStep: 1
			args: [{name: "service", value: "shop"}]
		} @exact()
	}
}

"maxSurge and maxUnavailable as counts or percentages": test.#TraitRender & _ro & {
	parameter: canary: {maxSurge: 1, maxUnavailable: "10%"}
	expect: outputs: rollout: spec: strategy: canary: {maxSurge: 1, maxUnavailable: "10%"}
}

"replicas, scaleDown and the deadline settings reach the Rollout": test.#TraitRender & _ro & {
	parameter: {replicas: 4, scaleDown: "onsuccess", progressDeadlineSeconds: 300, progressDeadlineAbort: true, revisionHistoryLimit: 3}
	expect: outputs: rollout: spec: {
		replicas: 4
		workloadRef: scaleDown: "onsuccess"
		progressDeadlineSeconds: 300
		progressDeadlineAbort:   true
		revisionHistoryLimit:    3
	}
}

"autoscaling scales the Rollout with an HPA, and leaves its replicas to it": test.#TraitRender & _ro & {
	parameter: autoscaling: {minReplicas: 2, maxReplicas: 10}
	expect: outputs: {
		rollout: spec: replicas?: _|_
		autoscaler: {
			apiVersion: "autoscaling/v2"
			kind:       "HorizontalPodAutoscaler"
			metadata: name: "shop"
			spec: {
				scaleTargetRef: {apiVersion: "argoproj.io/v1alpha1", kind: "Rollout", name: "shop"} @exact()
				minReplicas: 2
				maxReplicas: 10
				metrics: [{type: "Resource", resource: {name: "cpu", target: {type: "Utilization", averageUtilization: 80}}}] @exact()
			}
		}
	}
}

"Gateway API: a canary Service and an HTTPRoute over both, with the plugin moving the weights": test.#TraitRender & _ro & {
	parameter: canary: trafficRouting: gatewayAPI: {gateway: "public", gatewayNamespace: "envoy-gateway-system", hostnames: ["shop.example.com"], port: 8080}
	expect: outputs: {
		rollout: spec: strategy: canary: {
			stableService: "shop"
			canaryService: "shop-canary"
			trafficRouting: plugins: {
				"argoproj-labs/gatewayAPI": {httpRoute: "shop", namespace: "prod"} @exact()
			}
		}
		"canary-service": {
			apiVersion: "v1"
			kind:       "Service"
			metadata: name: "shop-canary"
			spec: {
				selector: {"app.oam.dev/component": "shop"} @exact()
				ports: [{name: "http", port: 8080, targetPort: 8080}] @exact()
			}
		}
		route: {
			apiVersion: "gateway.networking.k8s.io/v1"
			kind:       "HTTPRoute"
			metadata: name: "shop"
			spec: {
				parentRefs: [{name: "public", namespace: "envoy-gateway-system"}] @exact()
				hostnames: ["shop.example.com"]
				rules: [{
					matches: [{path: {type: "PathPrefix", value: "/"}}] @exact()
					backendRefs: [{name: "shop", port: 8080, weight: 100}, {name: "shop-canary", port: 8080, weight: 0}] @exact()
				}] @exact()
			}
		}
	}
}

"Gateway API with no hostnames answers for the listener's, on a path": test.#TraitRender & _ro & {
	parameter: canary: trafficRouting: gatewayAPI: {gateway: "public", port: 80, path: "/shop"}
	expect: outputs: route: spec: {
		parentRefs: [{name: "public"}]
		hostnames?: _|_
		rules: [{matches: [{path: value: "/shop"}]}]
	}
}

"blue-green: the component's Service goes live on promote, a preview Service shows the new version first": test.#TraitRender & _ro & {
	parameter: {strategy: "blueGreen", blueGreen: port: 80}
	expect: outputs: {
		rollout: spec: strategy: {
			canary?: _|_
			blueGreen: {
				activeService:          "shop"
				previewService:         "shop-preview"
				autoPromotionEnabled:   false
				scaleDownDelaySeconds:  30
				autoPromotionSeconds?:  _|_
				prePromotionAnalysis?:  _|_
				postPromotionAnalysis?: _|_
			}
		}
		"preview-service": {
			apiVersion: "v1"
			kind:       "Service"
			metadata: name: "shop-preview"
			spec: {
				selector: {"app.oam.dev/component": "shop"} @exact()
				ports: [{name: "http", port: 80, targetPort: 80}] @exact()
			}
		}
		"canary-service"?: _|_
		route?:            _|_
	}
}

"blue-green promoting itself after a wait, with analysis before and after": test.#TraitRender & _ro & {
	parameter: {
		strategy: "blueGreen"
		blueGreen: {
			port:                  80
			autoPromotion:         true
			autoPromotionSeconds:  120
			scaleDownDelaySeconds: 60
			prePromotionAnalysis: templates: [{name: "smoke"}]
			postPromotionAnalysis: {templates: [{name: "success-rate"}], args: [{name: "service", value: "shop"}]}
		}
	}
	expect: outputs: rollout: spec: strategy: blueGreen: {
		autoPromotionEnabled:  true
		autoPromotionSeconds:  120
		scaleDownDelaySeconds: 60
		prePromotionAnalysis: {templates: [{templateName: "smoke"}]} @exact()
		postPromotionAnalysis: {templates: [{templateName: "success-rate"}], args: [{name: "service", value: "shop"}]} @exact()
	}
}

"refuses blue-green without the port its preview Service serves": test.#TraitRender & _ro & {
	parameter: strategy: "blueGreen"
	expect: error:       =~"blueGreen\\.port"
}

"refuses a step that is two things at once": test.#TraitRender & _ro & {
	parameter: canary: steps: [{setWeight: 10, pause: {}}]
	expect: error: =~"steps"
}

"refuses a weight over 100": test.#TraitRender & _ro & {
	parameter: canary: steps: [{setWeight: 120}]
	expect: error: =~"120"
}

"refuses a pause duration Argo Rollouts can't read": test.#TraitRender & _ro & {
	parameter: canary: steps: [{pause: duration: "a minute"}]
	expect: error: =~"a minute"
}

"refuses autoscaling whose floor is over its ceiling": test.#TraitRender & _ro & {
	parameter: autoscaling: {minReplicas: 5, maxReplicas: 2}
	expect: error: =~"minReplicas"
}

"refuses traffic routing set for blue-green, which routes by Service": test.#TraitRender & _ro & {
	parameter: {strategy: "blueGreen", blueGreen: port: 80, canary: trafficRouting: gatewayAPI: {gateway: "public", port: 80}}
	expect: error: =~"trafficRouting"
}

// Status: a Rollout as the controller reports it, with its generations caught up.
_rollout: {
	metadata: {
		generation: *2 | int
		annotations: "rollout.argoproj.io/workload-generation": *"5" | string
	}
	status: {
		observedGeneration:         *"2" | string
		workloadObservedGeneration: *"5" | string
		replicas:                   *5 | int
		updatedReplicas:            *5 | int
		readyReplicas:              *5 | int
		availableReplicas:          *5 | int
		stableRS:                   *"6d4b9c8f7" | string
		currentPodHash:             *"6d4b9c8f7" | string
		...
	}
}

_status: test.#TraitStatus & _ro

"healthy when the Rollout is, with its ready pods": _status & {
	observed: outputs: rollout: _rollout & {status: {phase: "Healthy", currentStepIndex: 4}}
	expect: {
		healthy: true
		message: "Healthy: 5/5 ready on 6d4b9c8f7"
		details: {phase: "Healthy", stable: "6d4b9c8f7", step: "4/4", updated: "5", ready: "5"}
	}
}

"a canary paused at a step counts as healthy, saying where it waits and what to do": _status & {
	observed: outputs: rollout: _rollout & {status: {
		phase:            "Paused"
		message:          "CanaryPauseStep"
		currentStepIndex: 1
		updatedReplicas:  1
		currentPodHash:   "7f9c6b5d4"
		pauseConditions: [{reason: "CanaryPauseStep", startTime: "2026-12-11T10:00:00Z"}]
		canary: weights: canary: weight: 20
	}}
	expect: {
		healthy: true
		message: "Paused at step 2 of 4 (CanaryPauseStep): 1/5 on the new version, 20% of traffic. Promote it to go on"
		details: {phase: "Paused", step: "2/4", weight: "20", current: "7f9c6b5d4"}
	}
}

"a canary paused without traffic routing has no weight to report": _status & {
	observed: outputs: rollout: _rollout & {status: {phase: "Paused", message: "CanaryPauseStep", currentStepIndex: 1, updatedReplicas: 1}}
	expect: {
		healthy: true
		message: "Paused at step 2 of 4 (CanaryPauseStep): 1/5 on the new version. Promote it to go on"
		details: weight?: _|_
	}
}

"a blue-green paused before switching counts as healthy": _status & {
	parameter: {strategy: "blueGreen", blueGreen: port: 80}
	observed: outputs: rollout: _rollout & {status: {phase: "Paused", message: "BlueGreenPause", currentPodHash: "7f9c6b5d4"}}
	expect: {
		healthy: true
		message: "Paused before going live (BlueGreenPause): the new version is on shop-preview. Promote it to go on"
		details: step?: _|_
	}
}

"progressing is not healthy yet": _status & {
	observed: outputs: rollout: _rollout & {status: {phase: "Progressing", message: "more replicas need to be updated", currentStepIndex: 2, updatedReplicas: 2}}
	expect: {
		healthy: false
		message: "Progressing at step 3 of 4: more replicas need to be updated"
	}
}

"degraded says why, an abort naming the analysis that failed": _status & {
	observed: outputs: rollout: _rollout & {status: {phase: "Degraded", message: "RolloutAborted: Rollout aborted update to revision 3: Metric \"success-rate\" assessed Failed due to failed (1) > failureLimit (0)", currentStepIndex: 0}}
	expect: {
		healthy: false
		message: "Degraded: RolloutAborted: Rollout aborted update to revision 3: Metric \"success-rate\" assessed Failed due to failed (1) > failureLimit (0)"
	}
}

"behind the Deployment's latest change is not healthy": _status & {
	observed: outputs: rollout: _rollout & {
		metadata: annotations: "rollout.argoproj.io/workload-generation": "6"
		status: phase: "Healthy"
	}
	expect: {healthy: false, message: "Waiting for Argo Rollouts to take up the Deployment's latest change"}
}

"behind the Rollout's own latest change is not healthy": _status & {
	observed: outputs: rollout: _rollout & {
		metadata: generation: 3
		status: phase:        "Healthy"
	}
	expect: {healthy: false, message: "Waiting for Argo Rollouts to take up the Rollout's latest change"}
}

"no status yet": _status & {
	observed: outputs: rollout: metadata: generation: 1
	expect: {healthy: false, message: "Waiting for Argo Rollouts to take up the Rollout"}
}
