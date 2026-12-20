import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_deployment: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "policy-controller-webhook", namespace: context.namespace}}}
_slices: kube.#List & {$params: {
	resource: {apiVersion: "discovery.k8s.io/v1", kind: "EndpointSlice"}
	filter: {namespace: context.namespace, matchingLabels: "kubernetes.io/service-name": "webhook"}
}}
_webhook: kube.#Read & {$params: value: {apiVersion: "admissionregistration.k8s.io/v1", kind: "ValidatingWebhookConfiguration", metadata: name: "policy.sigstore.dev"}}

// Every read has run.
if _deployment.$returns != _|_ if _slices.$returns != _|_ if _webhook.$returns != _|_ {
	let D = _deployment.$returns
	let S = _slices.$returns
	let W = _webhook.$returns
	let DS = [if D.err == _|_ if D.value.status != _|_ {D.value.status}, {}][0]
	let Want = [if D.err == _|_ if D.value.spec.replicas != _|_ {D.value.spec.replicas}, 1][0]
	let Ready = [if DS.readyReplicas != _|_ {DS.readyReplicas}, 0][0]
	let Endpoints = [if S.err == _|_ if S.values.items != _|_ for s in S.values.items if s.endpoints != _|_ for e in s.endpoints
		if e.conditions != _|_ if e.conditions.ready != _|_ if e.conditions.ready {e}]
	let CA = [if W.err == _|_ if W.value.webhooks != _|_ for h in W.value.webhooks if h.clientConfig.caBundle != _|_ if h.clientConfig.caBundle != "" {h}]
	let Why = [
		if D.err != _|_ {"no webhook Deployment yet: \(D.err)"},
		if S.err != _|_ {"can't list the webhook's endpoints: \(S.err)"},
		if W.err != _|_ {"no pod webhook yet: \(W.err)"},
		if Ready < Want {"webhook \(Ready) of \(Want) ready: kubectl -n \(context.namespace) logs deployment/policy-controller-webhook"},
		if len(Endpoints) == 0 {"the webhook Service has no ready endpoint: kubectl -n \(context.namespace) get endpointslices -l kubernetes.io/service-name=webhook"},
		if len(CA) == 0 {"the controller hasn't written its CA into the policy.sigstore.dev webhook yet, so the API server can't call it"},
	]
	if len(Why) > 0 {
		waiting: builtin.#Fail & {$params: message: "policy-controller isn't answering admission yet, \(Why[0]): waiting for it"}
	}
}
