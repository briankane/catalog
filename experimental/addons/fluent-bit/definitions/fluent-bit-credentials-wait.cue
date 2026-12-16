import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
)

"fluent-bit-credentials-wait": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Waits until the Secret the fluent-bit addon's platform outputs read their credentials from has every key they name."
}
template: {
	// The Fluent Operator renders no agent config at all while an output names a Secret or key that is missing, so the
	// outputs that name credentials go only once the Secret has them. Only the keys' names are read into the message.
	read: kube.#Read & {$params: value: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {name: parameter.secret, namespace: parameter.namespace}
	}}
	let R = read.$returns
	let Err = [if R != _|_ if R.err != _|_ {R.err}, ""][0]
	let Missing = Err =~ "not found"
	let Name = "\(parameter.namespace)/\(parameter.secret)"
	let Data = [if R != _|_ if Err == "" if R.value.data != _|_ {R.value.data}, {}][0]
	let Absent = list.SortStrings([for k in parameter.keys if Data[k] == _|_ {k}])

	if R != _|_ && Err != "" && !Missing {
		fail: builtin.#Fail & {$params: message: "can't read \(Name): \(Err)"}
	}
	if R != _|_ && (Missing || Err == "") {
		wait: builtin.#ConditionalWait & {$params: {
			continue: !Missing && len(Absent) == 0
			if Missing {
				message: "waiting for the Secret \(Name), with keys \(strings.Join(list.SortStrings(parameter.keys), ", ")): the outputs that name credentials start once it has them. Make it with kubectl create secret generic -n \(parameter.namespace), or as a fluent-bit-output-credentials Config distributed there"
			}
			if !Missing && len(Absent) > 0 {
				message: "waiting for key\([if len(Absent) > 1 {"s"}, ""][0]) \(strings.Join(Absent, ", ")) in the Secret \(Name): the outputs that name credentials start once it has them"
			}
		}}
		if !Missing && len(Absent) == 0 {
			done: builtin.#Message & {$params: message: "\(Name) has every key the outputs name"}
		}
	}

	parameter: {
		// +usage=Namespace of the Secret
		namespace: string
		// +usage=Name of the Secret
		secret: string
		// +usage=Keys the Secret must hold
		keys: [...string]
	}
}
