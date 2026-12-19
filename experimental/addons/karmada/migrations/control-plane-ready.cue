import (
	"strconv"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.namespace
let Name = context.controlPlane

_karmada: kube.#Read & {$params: value: {apiVersion: "operator.karmada.io/v1alpha1", kind: "Karmada", metadata: {name: Name, namespace: NS}}}
_registrar: kube.#Read & {$params: value: {apiVersion: "v1", kind: "ConfigMap", metadata: {name: "karmada-registrar", namespace: NS}}}

if _karmada.$returns != _|_ if _registrar.$returns != _|_ {
	let K = _karmada.$returns
	let R = _registrar.$returns
	let Conds = [if K.err == _|_ if K.value.status != _|_ if K.value.status.conditions != _|_ {K.value.status.conditions}, []][0]
	let Ready = [for c in Conds if c.type == "Ready" {c}]
	let Data = [if R.err == _|_ if R.value.data != _|_ {R.value.data}, {}][0]
	let State = [if Data.state != _|_ {Data.state}, ""][0]
	let Days = [if Data.certificatesDaysLeft != _|_ {strconv.Atoi(Data.certificatesDaysLeft)}, -1][0]
	let Why = [
		if K.err != _|_ {"no Karmada \(NS)/\(Name) yet: \(K.err)"},
		if len(Ready) == 0 {"Karmada \(Name) reports no Ready condition yet: the operator is still making it"},
		if len(Ready) > 0 if Ready[0].status != "True" {"Karmada \(Name) is not ready: \([if Ready[0].message != _|_ {Ready[0].message}, Ready[0].reason][0])"},
		if R.err != _|_ {"no registrar status yet: \(R.err)"},
		if State != "Ready" {"the registrar is \([if State != "" {State}, "starting"][0])\([if Data.message != _|_ {": " + Data.message}, ""][0])"},
		if (*Data.registeredAs | "") != Name {"the registrar hasn't registered \(Name) with KubeVela yet"},
		if Days >= 0 && Days < 30 {"the control plane's certificates run out in \(Days) days (\(Data.certificatesNotAfter)), and the operator doesn't renew them: see the addon's docs on renewing them"},
	]
	if len(Why) > 0 {
		waiting: builtin.#Fail & {$params: message: "the Karmada control plane isn't ready yet: \(Why[0])"}
	}
}
