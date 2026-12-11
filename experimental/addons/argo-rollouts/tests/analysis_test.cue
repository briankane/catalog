import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"vela/test"
)

_analysis: {
	definition: "argo-rollouts/v1alpha1/analysis"
	crds: ["crds/argo-rollouts.yaml"]
	context: namespace: "prod"
}

_metric: {
	name:             *"success-rate" | string
	interval:         "1m"
	count:            3
	successCondition: "result[0] >= 0.95"
	provider: prometheus: {address: "http://prometheus-prometheus.monitoring.svc:9090", query: "sum(rate(http_requests_total{service=\"{{args.service}}\",code!~\"5..\"}[1m])) / sum(rate(http_requests_total{service=\"{{args.service}}\"}[1m]))"}
}

_template: {
	apiVersion: "argoproj.io/v1alpha1"
	kind:       "AnalysisTemplate"
	metadata: {name: "success-rate", namespace: "prod"}
	spec: {
		args: [{name: "service"}, {name: "threshold", value: "0.95"}, {name: "token", valueFrom: secretKeyRef: {name: "probe", key: "token"}}]
		metrics: [_metric]
	}
}

_clusterTemplate: {
	apiVersion: "argoproj.io/v1alpha1"
	kind:       "ClusterAnalysisTemplate"
	metadata: name: "error-budget"
	spec: metrics: [_metric & {name: "error-budget"}]
}

_runName: "success-rate-\(strings.SliceRunes(hex.Encode(sha256.Sum256("prod/success-rate/test-step-id")), 0, 10))"

_run: {
	_status: {...}
	out: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "AnalysisRun"
		metadata: {name: _runName, namespace: "prod"}
		spec: metrics: [_metric]
		status: _status
	}
}

"runs an AnalysisRun from the template, with the arguments given and the template's own": test.#WorkflowStepExec & _analysis & {
	parameter: {template: "success-rate", args: [{name: "service", value: "shop"}]}
	resources: [_template]
	expect: {
		phase:   "running"
		message: "Running analysis \(_runName): success-rate"
		resources: [{
			apiVersion: "argoproj.io/v1alpha1"
			kind:       "AnalysisRun"
			metadata: {
				name: _runName
				labels: "rollouts.oam.dev/template": "success-rate"
			}
			spec: {
				metrics: [_metric]
				args: [
					{name: "service", value: "shop"},
					{name: "threshold", value: "0.95"},
					{name: "token", value?: _|_, valueFrom: secretKeyRef: {name: "probe", key: "token"}},
				] @exact()
			}
		}]
	}
}

"an argument can override the template's, or come from a Secret": test.#WorkflowStepExec & _analysis & {
	parameter: {template: "success-rate", args: [{name: "service", value: "shop"}, {name: "threshold", secret: {name: "slo", key: "threshold"}}]}
	resources: [_template]
	expect: resources: [{
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "AnalysisRun"
		metadata: name: _runName
		spec: args: [_, {name: "threshold", value?: _|_, valueFrom: secretKeyRef: {name: "slo", key: "threshold"}}, _]
	}]
}

"fails when the template needs an argument nobody gave": test.#WorkflowStepExec & _analysis & {
	parameter: template: "success-rate"
	resources: [_template]
	expect: {phase: "failed", message: "AnalysisTemplate success-rate needs a value for its argument service"}
}

"reads a ClusterAnalysisTemplate when clusterScoped": test.#WorkflowStepExec & _analysis & {
	parameter: {template: "error-budget", clusterScoped: true}
	resources: [_clusterTemplate]
	expect: {
		phase: "running"
		calls: "vela/kube": "#Read": [{$params: value: {kind: "ClusterAnalysisTemplate", metadata: {name: "error-budget", namespace?: _|_}}}, ...]
		resources: [{apiVersion: "argoproj.io/v1alpha1", kind: "AnalysisRun", metadata: name: "error-budget-\(strings.SliceRunes(hex.Encode(sha256.Sum256("prod/error-budget/test-step-id")), 0, 10))", spec: metrics: [{name: "error-budget"}]}]
	}
}

"waits for a template that doesn't exist yet": test.#WorkflowStepExec & _analysis & {
	parameter: template: "success-rate"
	expect: {phase: "running", message: "Waiting for AnalysisTemplate success-rate in prod"}
}

"waits while the run measures": test.#WorkflowStepExec & _analysis & {
	parameter: {template: "success-rate", args: [{name: "service", value: "shop"}]}
	resources: [_template, (_run & {_status: {phase: "Running", metricResults: [{name: "success-rate", phase: "Running", count: 1, successful: 1}]}}).out]
	expect: {phase: "running", message: "Running analysis \(_runName): success-rate 1/3 measured"}
}

"passes once the run is successful": test.#WorkflowStepExec & _analysis & {
	parameter: {template: "success-rate", args: [{name: "service", value: "shop"}]}
	resources: [_template, (_run & {_status: {phase: "Successful", metricResults: [{name: "success-rate", phase: "Successful", count: 3, successful: 3}]}}).out]
	expect: {phase: "succeeded", message: "Analysis \(_runName) passed: success-rate 3/3 successful"}
}

"fails when the run fails, naming the metric": test.#WorkflowStepExec & _analysis & {
	parameter: {template: "success-rate", args: [{name: "service", value: "shop"}]}
	resources: [_template, (_run & {_status: {phase: "Failed", message: "Metric \"success-rate\" assessed Failed due to failed (1) > failureLimit (0)", metricResults: [{name: "success-rate", phase: "Failed", count: 1, failed: 1}]}}).out]
	expect: {phase: "failed", message: "Analysis \(_runName) failed: Metric \"success-rate\" assessed Failed due to failed (1) > failureLimit (0)"}
}

"an inconclusive run fails the step too": test.#WorkflowStepExec & _analysis & {
	parameter: {template: "success-rate", args: [{name: "service", value: "shop"}]}
	resources: [_template, (_run & {_status: {phase: "Inconclusive", metricResults: [{name: "success-rate", phase: "Inconclusive", count: 3, inconclusive: 3}]}}).out]
	expect: {phase: "failed", message: =~"Analysis \(_runName) was inconclusive"}
}

"runs on the cluster named": test.#WorkflowStepExec & _analysis & {
	parameter: {template: "success-rate", cluster: "prod-east"}
	mocks: "vela/kube": "#Read": {$returns: err: "not found"}
	expect: calls: "vela/kube": "#Read": [{$params: cluster: "prod-east"}, ...]
}

"refuses an argument with both a value and a Secret": test.#WorkflowStepExec & _analysis & {
	parameter: {template: "success-rate", args: [{name: "service", value: "shop", secret: {name: "s", key: "k"}}]}
	resources: [_template]
	expect: {phase: "failed", message: =~"args service: give a value or a secret, not both"}
}
