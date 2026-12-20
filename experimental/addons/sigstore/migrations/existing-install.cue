import (
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

// policy-controller's webhooks, by the names every install of it uses.
_reads: {for k in ["MutatingWebhookConfiguration", "ValidatingWebhookConfiguration"] for n in ["policy.sigstore.dev", "defaulting.clusterimagepolicy.sigstore.dev", "validating.clusterimagepolicy.sigstore.dev"] {
	"\(k)/\(n)": kube.#Read & {$params: value: {apiVersion: "admissionregistration.k8s.io/v1", kind: k, metadata: name: n}}
}}

if len([for _, r in _reads if r.$returns == _|_ {r}]) == 0 {
	// A read that finds nothing is no webhook; any other failure stops the guard.
	let Failed = [for _, r in _reads if r.$returns.err != _|_ if !(r.$returns.err =~ "not found") {r.$returns.err}]
	let Objects = [for _, r in _reads if r.$returns.err == _|_ if r.$returns.value != _|_ {r.$returns.value}]
	// The addon's own webhooks, by its Application's label or, installed with Argo CD, by the Application's tracking
	// annotation; and what a plain helm install of the policy-controller release in cosign-system left, which the
	// shared install takes over in place.
	let Foreign = [for o in Objects
		let A = [if o.metadata.annotations != _|_ {o.metadata.annotations}, {}][0]
		let L = [if o.metadata.labels != _|_ {o.metadata.labels}, {}][0]
		let Ours = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"] == "addon-sigstore"}, false][0]
		let Argo = [if A["argocd.argoproj.io/tracking-id"] != _|_ {strings.HasPrefix(A["argocd.argoproj.io/tracking-id"], "policy-controller:")}, false][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		let ReleaseNS = [if A["meta.helm.sh/release-namespace"] != _|_ {A["meta.helm.sh/release-namespace"]}, ""][0]
		if !Ours && !Argo
		if Release != context.release || ReleaseNS != context.releaseNamespace {
			"\(strings.ToLower(o.kind)) \(o.metadata.name)\([if Release != "" {" (Helm release \(ReleaseNS)/\(Release))"}, ""][0])"
		}]
	if len(Failed) > 0 {
		readFailed: builtin.#Fail & {$params: message: "can't read the admission webhooks here: \(Failed[0])"}
	}
	if len(Failed) == 0 if len(Foreign) > 0 {
		foreign: builtin.#Fail & {$params: message: "this cluster already runs policy-controller that the sigstore addon didn't install: \(strings.Join(Foreign, ", ")). Nothing was changed. Enable the addon with chartInstall=false to use it with the crate's definitions, or remove it first"}
	}
}
