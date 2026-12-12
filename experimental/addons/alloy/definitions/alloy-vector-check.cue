import (
	"vela/builtin"
	"vela/kube"
)

"alloy-vector-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Refuses the alloy addon's pod log collection while the vector addon is enabled, so each cluster has one log tailer."
}
template: {
	// The vector addon's Application, on the hub. Its parameters can't be read from here, so an enabled vector counts
	// as collecting logs, whichever source it runs.
	read: kube.#Read & {$params: value: {
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: {name: "addon-vector", namespace: "vela-system"}
	}}
	let R = read.$returns
	let Err = [if R != _|_ if R.err != _|_ {R.err}, ""][0]
	let Missing = Err =~ "not found"
	let Found = R != _|_ && Err == ""

	if Found {
		fail: builtin.#Fail & {$params: message: "the vector addon is enabled, and its agents collect pod logs: one log tailer per cluster, so enable alloy with logs.collect=off, which keeps its events, traces, profiles and metrics. Vector's parameters can't be read from here, so this holds whatever source it runs"}
	}
	if R != _|_ && !Found && !Missing {
		fail: builtin.#Fail & {$params: message: "can't read vela-system/addon-vector, to check for the vector addon: \(Err)"}
	}
	if Missing {
		message: builtin.#Message & {$params: message: "No vector addon: Alloy collects pod logs (logs.collect=\(parameter.collect))"}
	}

	parameter: {
		// +usage=The addon's logs.collect, all or selected
		collect: "all" | "selected"
	}
}
