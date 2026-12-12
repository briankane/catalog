rollout: {
	type:        "trait"
	alias:       "Argo Rollout"
	description: "Rolls the component's Deployment out a step at a time, as a canary or blue-green: an Argo Rollouts Rollout takes over its pods, and the Deployment stays as the template."
	attributes: {
		appliesToWorkloads: ["deployments.apps"]
		// The autoscalers set the Deployment's replicas, which the Rollout keeps at none; Kruise Rollout's traits would
		// take the same Deployment's rollout.
		conflictsWith: [
			"scaler", "hpa", "cpuscaler", "keda-v1alpha1-autoscaler", "keda-v1alpha1-http-autoscaler", "keda-auto-scaler",
			"kruise-rollout-v1alpha1-rollout", "kruise-rollout", "rolling-release",
		]
		podDisruptive: false
		status: {
			// A pause is healthy: the deploy step waits for every trait, and a canary waiting for a promote would hold it
			// for good, so the promote step after it never ran.
			healthPolicy: #"""
				_r: context.outputs.rollout
				_s: *_r.status | {}
				_caughtUp: (*_s.observedGeneration | "") == "\(*_r.metadata.generation | 0)" && (*_r.metadata.annotations["rollout.argoproj.io/workload-generation"] | "") == (*_s.workloadObservedGeneration | "")
				_phase: *_s.phase | ""
				isHealth: _caughtUp && (_phase == "Healthy" || _phase == "Paused")
				"""#
			customStatus: #"""
				_r: context.outputs.rollout
				_s: *_r.status | {}
				_phase: *_s.phase | ""
				_steps: *_r.spec.strategy.canary.steps | []
				_at: "step \((*_s.currentStepIndex | 0) + 1) of \(len(_steps))"
				_why: *_s.pauseConditions[0].reason | *_s.message | "paused"
				_weight: [if _s.canary.weights.canary.weight != _|_ {", \(_s.canary.weights.canary.weight)% of traffic"}, ""][0]
				_preview: *_r.spec.strategy.blueGreen.previewService | ""
				_msg: [if _s.message != _|_ if _s.message != "" {": \(_s.message)"}, ""][0]
				message: [
					if _phase == "" {"Waiting for Argo Rollouts to take up the Rollout"},
					if (*_s.observedGeneration | "") != "\(*_r.metadata.generation | 0)" {"Waiting for Argo Rollouts to take up the Rollout's latest change"},
					if (*_r.metadata.annotations["rollout.argoproj.io/workload-generation"] | "") != (*_s.workloadObservedGeneration | "") {
						"Waiting for Argo Rollouts to take up the Deployment's latest change"
					},
					if _phase == "Healthy" {"Healthy: \(*_s.readyReplicas | 0)/\(*_s.replicas | 0) ready on \(*_s.stableRS | "")"},
					if _phase == "Paused" if _preview != "" {"Paused before going live (\(_why)): the new version is on \(_preview). Promote it to go on"},
					if _phase == "Paused" if len(_steps) > 0 {
						"Paused at \(_at) (\(_why)): \(*_s.updatedReplicas | 0)/\(*_s.replicas | 0) on the new version\(_weight). Promote it to go on"
					},
					if _phase == "Paused" {"Paused (\(_why)). Promote it to go on"},
					if _phase == "Progressing" if len(_steps) > 0 {"Progressing at \(_at)\(_msg)"},
					"\(_phase)\(_msg)",
				][0]
				"""#
			details: #"""
				$r: context.outputs.rollout
				$s: *$r.status | {}
				$steps: *$r.spec.strategy.canary.steps | []
				if $s.phase != _|_ {phase: $s.phase}
				if $s.stableRS != _|_ {stable: $s.stableRS}
				if $s.currentPodHash != _|_ {current: $s.currentPodHash}
				$i: *$s.currentStepIndex | 0
				if len($steps) > 0 {step: "\([if $i >= len($steps) {len($steps)}, $i + 1][0])/\(len($steps))"}
				if $s.canary.weights.canary.weight != _|_ {weight: "\($s.canary.weights.canary.weight)"}
				if $s.updatedReplicas != _|_ {updated: "\($s.updatedReplicas)"}
				if $s.readyReplicas != _|_ {ready: "\($s.readyReplicas)"}
				"""#
		}
	}
}

template: {
	_name:     context.name
	_strategy: *parameter.strategy | "canary"
	_c: *parameter.canary | {}
	_bg: *parameter.blueGreen | {}
	_gw: *_c.trafficRouting.gatewayAPI | {}
	_hasGW:       _c.trafficRouting.gatewayAPI != _|_
	_previewName: "\(_name)-preview"
	_canaryName:  "\(_name)-canary"

	_analysis: {
		in: {...}
		out: {
			templates: [for t in in.templates {
				templateName: t.name
				if t.clusterScoped != _|_ if t.clusterScoped {clusterScope: true}
			}]
			if in.args != _|_ {args: [for a in in.args {
				name: a.name
				if a.value != _|_ {value: a.value}
				if a.secret != _|_ {valueFrom: secretKeyRef: a.secret}
				if a.podTemplateHash != _|_ {valueFrom: podTemplateHashValue: a.podTemplateHash}
			}]}
			if in.startingStep != _|_ {startingStep: in.startingStep}
		}
	}

	errs: [
		if _strategy == "blueGreen" if _bg.port == _|_ {"strategy blueGreen needs blueGreen.port: the port its preview Service serves"},
		if _strategy == "blueGreen" if _c.trafficRouting != _|_ {"strategy blueGreen switches Services, so canary.trafficRouting doesn't apply: drop it, or use strategy canary"},
		if parameter.autoscaling != _|_ if parameter.autoscaling.minReplicas > parameter.autoscaling.maxReplicas {"autoscaling.minReplicas is over autoscaling.maxReplicas"},
	]

	outputs: {
		rollout: {
			apiVersion: "argoproj.io/v1alpha1"
			kind:       "Rollout"
			metadata: name: _name
			spec: {
				if parameter.autoscaling == _|_ {replicas: parameter.replicas}
				workloadRef: {
					apiVersion: "apps/v1"
					kind:       "Deployment"
					name:       context.name
					scaleDown:  parameter.scaleDown
				}
				if parameter.progressDeadlineSeconds != _|_ {progressDeadlineSeconds: parameter.progressDeadlineSeconds}
				if parameter.progressDeadlineAbort != _|_ {progressDeadlineAbort: parameter.progressDeadlineAbort}
				if parameter.revisionHistoryLimit != _|_ {revisionHistoryLimit: parameter.revisionHistoryLimit}
				strategy: {
					if _strategy == "canary" {canary: {
						maxSurge:       *_c.maxSurge | "25%"
						maxUnavailable: *_c.maxUnavailable | 0
						steps: [for s in *_c.steps | [{setWeight: 20}, {pause: duration: "1m"}, {setWeight: 50}, {pause: duration: "1m"}] {
							if s.setWeight != _|_ {setWeight: s.setWeight}
							if s.pause != _|_ {pause: s.pause}
							if s.analysis != _|_ {analysis: (_analysis & {in: s.analysis}).out}
						}]
						if _c.analysis != _|_ {analysis: (_analysis & {in: _c.analysis}).out}
						if _hasGW {
							stableService: _name
							canaryService: _canaryName
							trafficRouting: plugins: "argoproj-labs/gatewayAPI": {httpRoute: _name, namespace: context.namespace}
						}
					}}
					if _strategy == "blueGreen" {blueGreen: {
						activeService:         _name
						previewService:        _previewName
						autoPromotionEnabled:  *_bg.autoPromotion | false
						scaleDownDelaySeconds: *_bg.scaleDownDelaySeconds | 30
						if _bg.autoPromotionSeconds != _|_ {autoPromotionSeconds: _bg.autoPromotionSeconds}
						if _bg.prePromotionAnalysis != _|_ {prePromotionAnalysis: (_analysis & {in: _bg.prePromotionAnalysis}).out}
						if _bg.postPromotionAnalysis != _|_ {postPromotionAnalysis: (_analysis & {in: _bg.postPromotionAnalysis}).out}
					}}
				}
			}
		}

		if _strategy == "blueGreen" if _bg.port != _|_ {"preview-service": _service & {_n: _previewName, _port: _bg.port}}

		if _strategy == "canary" if _hasGW {
			"canary-service": _service & {_n: _canaryName, _port: _gw.port}
			route: {
				apiVersion: "gateway.networking.k8s.io/v1"
				kind:       "HTTPRoute"
				metadata: name: _name
				spec: {
					parentRefs: [{
						name: _gw.gateway
						if _gw.gatewayNamespace != _|_ {namespace: _gw.gatewayNamespace}
					}]
					if _gw.hostnames != _|_ {hostnames: _gw.hostnames}

					// Argo Rollouts moves these weights as the canary steps on.
					rules: [{
						matches: [{path: {type: "PathPrefix", value: *_gw.path | "/"}}]
						backendRefs: [{name: _name, port: _gw.port, weight: 100}, {name: _canaryName, port: _gw.port, weight: 0}]
					}]
				}
			}
		}

		if parameter.autoscaling != _|_ {autoscaler: {
			apiVersion: "autoscaling/v2"
			kind:       "HorizontalPodAutoscaler"
			metadata: name: _name
			spec: {
				scaleTargetRef: {apiVersion: "argoproj.io/v1alpha1", kind: "Rollout", name: _name}
				minReplicas: parameter.autoscaling.minReplicas
				maxReplicas: parameter.autoscaling.maxReplicas
				metrics: [{type: "Resource", resource: {name: "cpu", target: {type: "Utilization", averageUtilization: parameter.autoscaling.cpuUtilization}}}]
			}
		}}
	}

	// A Service over the component's pods; Argo Rollouts narrows it to one ReplicaSet's.
	_service: {
		_n:         string
		_port:      int
		apiVersion: "v1"
		kind:       "Service"
		metadata: name: _n
		spec: {
			selector: "app.oam.dev/component": context.name
			ports: [{name: "http", port: _port, targetPort: _port}]
		}
	}

	#AnalysisRef: {
		// +usage=AnalysisTemplates to run, each by name
		// +ui:label=Templates
		// +ui:rowKey=name
		templates: [...{
			// +usage=Name of the AnalysisTemplate, such as an argo-rollouts/v1alpha1/analysis-template component's
			// +ui:label=Name
			name: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
			// +usage=A ClusterAnalysisTemplate rather than one in the Application's namespace
			// +ui:label=Cluster Scoped
			clusterScoped?: bool
		}] & [_, ...]
		// +usage=Values for the templates' arguments
		// +ui:label=Arguments
		// +ui:rowKey=name
		args?: [...{
			// +usage=The argument's name, as the template declares it
			// +ui:label=Name
			name: string & !=""
			// +usage=Its value
			// +ui:label=Value
			value?: string
			// +usage=Its value from a key of a Secret in the Application's namespace, for a token
			// +ui:label=From Secret
			secret?: {
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				name: string & !=""
				// +ui:label=Key
				key: string & !=""
			}
			// +usage=The pod template hash of the Stable or Latest ReplicaSet, to query one version's pods
			// +ui:label=Pod Template Hash
			podTemplateHash?: "Stable" | "Latest"
		}]
	}

	parameter: {
		// +usage=canary moves the new version in a step at a time, beside the old one; blueGreen brings it up whole on a preview Service, then switches the component's Service over on promote
		// +ui:label=Strategy
		// +ui:optionLabel=canary:Canary
		// +ui:optionLabel=blueGreen:Blue-green
		strategy: *"canary" | "blueGreen"
		// +usage=How the canary steps on. Default: a fifth of the pods for a minute, then half for a minute, then all
		// +ui:label=Canary
		// +ui:showWhen=strategy == "canary"
		canary?: {
			// +usage=The steps, in order: set the share of pods (or of traffic, with trafficRouting) on the new version, pause (for a time, or until promoted), or run an analysis that must pass. Once past the last, the new version takes everything
			// +ui:label=Steps
			// +ui:oneOf
			steps?: [...close({
				// +usage=Percent of pods, or of traffic with trafficRouting, on the new version
				// +ui:label=Set Weight
				setWeight: int & >=0 & <=100
			}) | close({
				// +usage=Wait here: for a time, or with no duration until a promote
				// +ui:label=Pause
				pause: {
					// +usage=How long, such as 30s, 5m or 1h. Leave empty to wait for a promote
					// +ui:label=Duration
					// +ui:type=Duration
					duration?: =~"^[0-9]+(s|m|h)?$"
				}
			}) | close({
				// +usage=Run AnalysisTemplates here, and go on only once they pass
				// +ui:label=Analysis
				analysis: #AnalysisRef
			})]
			// +usage=Pods over replicas the canary may add at once: a count or a percentage. Default: 25%
			// +ui:advanced
			// +ui:label=Max Surge
			maxSurge?: int & >=0 | =~"^[0-9]+%$"
			// +usage=Pods under replicas allowed while it steps: a count or a percentage. Default: 0
			// +ui:advanced
			// +ui:label=Max Unavailable
			maxUnavailable?: int & >=0 | =~"^[0-9]+%$"
			// +usage=AnalysisTemplates run in the background through the whole canary, from a step on: one failing aborts it
			// +ui:label=Background Analysis
			analysis?: {
				#AnalysisRef

				// +usage=The step to start at, counted from 0. Default: the first
				// +ui:label=Starting Step
				startingStep?: int & >=0
			}
			// +usage=Move traffic by weight instead of by pod count
			// +ui:label=Traffic Routing
			trafficRouting?: {
				// +usage=Through a Gateway API HTTPRoute the trait renders over the component's Service and a canary Service. Needs the addon's gatewayAPI parameter, and a Gateway
				// +ui:label=Gateway API
				gatewayAPI: {
					// +usage=The Gateway the route attaches to
					// +ui:label=Gateway
					// +ui:placeholder=public
					gateway: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
					// +usage=The Gateway's namespace. Default: the Application's
					// +ui:label=Gateway Namespace
					gatewayNamespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
					// +usage=Hostnames the route answers for. Default: the listener's
					// +ui:label=Hostnames
					hostnames?: [...string]
					// +usage=Path prefix the route matches. Default: /
					// +ui:label=Path
					path?: =~"^/"
					// +usage=The port the component serves on, and both Services expose
					// +ui:label=Port
					// +ui:placeholder=8080
					port: int & >0 & <65536
				}
			}
		}
		// +usage=How blue-green switches over
		// +ui:label=Blue-green
		// +ui:showWhen=strategy == "blueGreen"
		blueGreen?: {
			// +usage=The port the component serves on, which the preview Service exposes. The component's own Service, from its exposed ports, is the active one
			// +ui:label=Port
			// +ui:placeholder=8080
			port: int & >0 & <65536
			// +usage=Switch over without a promote, once the new version is ready. Default: off, so a promote step or the kubectl plugin decides
			// +ui:label=Auto Promotion
			autoPromotion?: bool
			// +usage=With autoPromotion, how long the new version waits ready before the switch, in seconds
			// +ui:label=Auto Promotion Seconds
			// +ui:showWhen=autoPromotion
			autoPromotionSeconds?: int & >0
			// +usage=How long the old version keeps running after the switch, in seconds, so clients holding it finish. Default: 30
			// +ui:advanced
			// +ui:label=Scale Down Delay Seconds
			scaleDownDelaySeconds?: int & >=0
			// +usage=AnalysisTemplates that must pass on the preview before the switch
			// +ui:label=Pre-promotion Analysis
			prePromotionAnalysis?: #AnalysisRef
			// +usage=AnalysisTemplates that must pass after the switch, or it switches back
			// +ui:label=Post-promotion Analysis
			postPromotionAnalysis?: #AnalysisRef
		}
		// +usage=Pods the Rollout runs. Ignored with autoscaling
		// +ui:label=Replicas
		replicas: *1 | int & >=0
		// +usage=Scale the Rollout with a HorizontalPodAutoscaler on CPU, in place of replicas
		// +ui:label=Autoscaling
		autoscaling?: {
			// +ui:label=Min Replicas
			minReplicas: *1 | int & >=1
			// +ui:label=Max Replicas
			// +ui:placeholder=10
			maxReplicas: int & >=1
			// +usage=Average CPU use, as a percentage of requests, to hold the pods at. Default: 80
			// +ui:label=CPU Utilization
			cpuUtilization: *80 | int & >0 & <=100
		}
		// +usage=What happens to the Deployment's own pods: progressively scales it down as the Rollout's come up, onsuccess once the Rollout is healthy, never leaves it running. Take it off the trait only after scaling the Deployment back up
		// +ui:label=Scale Down
		// +ui:optionLabel=progressively:As the Rollout comes up
		// +ui:optionLabel=onsuccess:Once the Rollout is healthy
		// +ui:optionLabel=never:Never
		scaleDown: *"progressively" | "onsuccess" | "never"
		// +usage=Seconds a step may take to make progress before the Rollout reads as degraded
		// +ui:advanced
		// +ui:label=Progress Deadline Seconds
		progressDeadlineSeconds?: int & >0
		// +usage=Abort, back to the stable version, once the progress deadline passes
		// +ui:advanced
		// +ui:label=Abort On Deadline
		progressDeadlineAbort?: bool
		// +usage=Old ReplicaSets kept, to roll back to. Default: 10
		// +ui:advanced
		// +ui:label=Revision History
		revisionHistoryLimit?: int & >=0
	}
}
