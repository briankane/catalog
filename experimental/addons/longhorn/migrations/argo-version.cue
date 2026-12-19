import (
	"regexp"
	"strconv"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

if context.installWith == "argo" {
	_controller: kube.#Read & {$params: value: {
		apiVersion: "apps/v1"
		kind:       "StatefulSet"
		metadata: {name: "argocd-application-controller", namespace: context.argoNamespace}
	}}

	if _controller.$returns != _|_ {
		let R = _controller.$returns
		let L = [if R.err == _|_ if R.value.metadata.labels != _|_ {R.value.metadata.labels}, {}][0]
		let Image = [if R.err == _|_ if R.value.spec.template.spec.containers != _|_ for c in R.value.spec.template.spec.containers {c.image}, ""][0]
		let Tag = [if Image =~ ":v?[0-9]" {regexp.FindSubmatch(":(v?[0-9][^@]*)", Image)[1]}, ""][0]
		// The chart labels the controller with Argo CD's version; the image tag says the same where a label is missing.
		let Version = [if L["app.kubernetes.io/version"] != _|_ {L["app.kubernetes.io/version"]}, Tag][0]
		let M = [if Version =~ "^v?[0-9]+\\.[0-9]+" {regexp.FindSubmatch("^v?([0-9]+)\\.([0-9]+)", Version)}, []][0]
		if R.err != _|_ {
			missing: builtin.#Fail & {$params: message: "installWith=argo needs Argo CD 3.3 or later in \(context.argoNamespace), and its application controller can't be read there: \(R.err). Enable the argocd addon first, or install with flux"}
		}
		if R.err == _|_ if len(M) == 0 {
			unknown: builtin.#Fail & {$params: message: "installWith=argo needs Argo CD 3.3 or later, and the version of \(context.argoNamespace)/argocd-application-controller can't be read (no app.kubernetes.io/version label, image \(Image)). Nothing was changed"}
		}
		if R.err == _|_ if len(M) == 3 {
			let Major = strconv.Atoi(M[1])
			let Minor = strconv.Atoi(M[2])
			if Major < 3 || (Major == 3 && Minor < 3) {
				old: builtin.#Fail & {$params: message: "installWith=argo needs Argo CD 3.3 or later, the first to run a chart's pre-delete hook, and \(context.argoNamespace) runs \(Version): Longhorn's uninstall would never run, leaving its admission webhooks refusing every PVC and Node update. Nothing was changed. Upgrade Argo CD (the argocd addon's version 9.4.0 or later), or install with flux"}
			}
		}
	}
}
