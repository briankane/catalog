import "vela/test"

_trait: {
	definition: "fluent-bit/v1alpha1/logs"
	context: {name: "api", appName: "payments", namespace: "payments"}
}
_logs: _trait & {
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "api", spec: template: spec: containers: [{name: "api", image: "ghcr.io/acme/payments-api:1.4.2"}]}
}

"a parser, as the pods' fluentbit.io/parser annotation": test.#TraitRender & _logs & {
	parameter: parser: "json"
	expect: output: spec: template: metadata: {
		annotations: {"fluentbit.io/parser": "json"} @exact()
	}
}

"drop rules, as the annotations the addon's drop filter reads, levels in lower case": test.#TraitRender & _logs & {
	parameter: {
		parser: "nginx"
		drop: {levels: ["DEBUG", "trace"], paths: ["/healthz", "/readyz"]}
	}
	expect: output: spec: template: metadata: {
		annotations: {
			"fluentbit.io/parser":                   "nginx"
			"fluent-bit.addons.oam.dev/drop-levels": "debug,trace"
			"fluent-bit.addons.oam.dev/drop-paths":  "/healthz,/readyz"
		} @exact()
	}
}

"exclude collects nothing, whatever else is set": test.#TraitRender & _logs & {
	parameter: {exclude: true, parser: "json", drop: levels: ["debug"]}
	expect: output: spec: template: metadata: {
		annotations: {"fluentbit.io/exclude": "true"} @exact()
	}
}

"a CronJob's annotations go on its job template's pods": test.#TraitRender & _trait & {
	workload: {apiVersion: "batch/v1", kind: "CronJob", metadata: name: "report", spec: {schedule: "0 * * * *", jobTemplate: spec: template: spec: containers: [{name: "r", image: "busybox"}]}}
	parameter: parser: "logfmt"
	expect: output: spec: jobTemplate: spec: template: metadata: annotations: "fluentbit.io/parser": "logfmt"
}

"refuses a parser the agents don't have": test.#TraitRender & _logs & {
	parameter: parser: "klog"
	expect: error:     =~"parser"
}

"refuses a path with a comma, which would split it": test.#TraitRender & _logs & {
	parameter: drop: paths: ["/a,/b"]
	expect: error: =~"paths"
}
