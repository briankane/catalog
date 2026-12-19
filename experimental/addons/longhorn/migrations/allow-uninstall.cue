import (
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

if context.allowUninstall {
	_volumes: kube.#List & {$params: {
		resource: {apiVersion: "longhorn.io/v1beta2", kind: "Volume"}
		filter: namespace: context.namespace
	}}

	if _volumes.$returns != _|_ {
		let R = _volumes.$returns
		// A cluster without Longhorn's CRDs has no volumes to lose.
		let Unserved = R.err != _|_ && (R.err =~ "no matches for kind" || R.err =~ "could not find the requested resource" || R.err =~ "the server could not find")
		let Items = [if R.err == _|_ if R.values != _|_ if R.values.items != _|_ {R.values.items}, []][0]
		let Names = list.SortStrings([for v in Items {v.metadata.name}])
		if R.err != _|_ if !Unserved {
			readFailed: builtin.#Fail & {$params: message: "can't list Longhorn's volumes here, so can't tell whether allowUninstall would delete any: \(R.err)"}
		}
		if R.err == _|_ if len(Names) > 0 {
			let Shown = strings.Join(list.Slice(Names, 0, [if len(Names) > 5 {5}, len(Names)][0]), ", ")
			let More = [if len(Names) > 5 {" and \(len(Names)-5) more"}, ""][0]
			volumes: builtin.#Fail & {$params: message: "allowUninstall=true is refused while \(len(Names)) Longhorn volume\([if len(Names) > 1 {"s"}, ""][0]) exist\([if len(Names) > 1 {""}, "s"][0]) in \(context.namespace) (\(Shown)\(More)): uninstalling deletes every volume and its data. Nothing was changed. Delete the claims and wait for their volumes to go, then set it again"}
		}
	}
}
