import (
	"regexp"
	"strconv"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

let NS = context.namespace

_kept: kube.#Read & {$params: value: {apiVersion: "longhorn.io/v1beta2", kind: "Setting", metadata: {name: "current-longhorn-version", namespace: NS}}}

// The pattern for a version's major, minor and patch.
_semver: "^v?([0-9]+)\\.([0-9]+)\\.([0-9]+)"

if _kept.$returns != _|_ if _kept.$returns.err == _|_ {
	let Kept = [if _kept.$returns.value.value != _|_ {_kept.$returns.value.value}, ""][0]
	if Kept =~ _semver if context.version =~ _semver {
		let KM = regexp.FindSubmatch(_semver, Kept)
		let WM = regexp.FindSubmatch(_semver, context.version)
		let K = [strconv.Atoi(KM[1]), strconv.Atoi(KM[2]), strconv.Atoi(KM[3])]
		let W = [strconv.Atoi(WM[1]), strconv.Atoi(WM[2]), strconv.Atoi(WM[3])]
		let Older = W[0] < K[0] || (W[0] == K[0] && W[1] < K[1]) || (W[0] == K[0] && W[1] == K[1] && W[2] < K[2])
		if Older {
			older: builtin.#Fail & {$params: message: "Longhorn's settings in \(NS) record \(Kept), kept from an earlier install, and \(context.version) is older: longhorn-manager refuses to downgrade and would not start. Nothing was changed. Install \(regexp.ReplaceAll("^v", Kept, "")) or later"}
		}
	}
}
