import (
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_server: kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "velaux-server", namespace: "vela-system"}}}

if _server.$returns != _|_ {
	let R = _server.$returns
	if R.err != _|_ if R.err !~ "not found" {
		readFailed: builtin.#Fail & {$params: message: "can't read the Deployment vela-system/velaux-server here: \(R.err)"}
	}
	if R.err == _|_ {
		let M = R.value.metadata
		let L = [if M.labels != _|_ {M.labels}, {}][0]
		let A = [if M.annotations != _|_ {M.annotations}, {}][0]
		let App = [if L["app.oam.dev/name"] != _|_ {L["app.oam.dev/name"]}, ""][0]
		let Release = [if A["meta.helm.sh/release-name"] != _|_ {A["meta.helm.sh/release-name"]}, ""][0]
		let Ours = App == "addon-velaux" || (App == "" && Release == context.release)
		// Only the adopt Job, which runs with the vela installer, marks the 1.x addon's objects for the chart.
		if Ours && App == "addon-velaux" && Release == "" && context.installWith != "vela" {
			viaVela: builtin.#Fail & {$params: message: "vela-system/velaux-server is still the 1.x addon's own, and 2.0.0 takes it over with the vela installer only. Upgrade with installWith=vela first, then switch installWith to \(context.installWith). Nothing was changed"}
		}
		if !Ours {
			let Who = [
				if App == "addon-velaux-prerelease" {"the velaux-prerelease addon. Disable it first (vela addon disable velaux-prerelease): VelaUX's records stay in its datastore, and this addon picks them up"},
				if App != "" {"the Application \(App), which this addon can't take over. Remove it first"},
				if Release != "" {"the Helm release \(Release). Uninstall it first, or set releaseName=\(Release) to take it over"},
				"something other than KubeVela or Helm. Delete it first",
			][0]
			foreign: builtin.#Fail & {$params: message: "vela-system/velaux-server is already running, installed by \(Who). Nothing was changed"}
		}
	}
}
