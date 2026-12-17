import (
	"vela/builtin"
	"vela/kube"
)

"ocm-hub-ready": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Waits for the OCM hub the addon installed to be applied and rolled out, webhooks included, before the charts that need them."
}
template: {
	manager: kube.#Read & {$params: value: {apiVersion: "operator.open-cluster-management.io/v1", kind: "ClusterManager", metadata: name: "cluster-manager"}}

	let Conditions = [if manager.$returns != _|_ if manager.$returns.value != _|_ if manager.$returns.value.status != _|_ if manager.$returns.value.status.conditions != _|_ {manager.$returns.value.status.conditions}, []][0]
	let Has = {
		_type:   string
		_status: string
		out: len([for c in Conditions if c.type == _type && c.status == _status {c}]) > 0
	}
	let Ready = (Has & {_type: "Applied", _status: "True"}).out && (Has & {_type: "Progressing", _status: "False"}).out

	wait: builtin.#ConditionalWait & {
		$params: {
			continue: Ready
			if !Ready {message: "Waiting for the OCM hub's controllers and webhooks to roll out"}
		}
	}
}
