import (
	"regexp"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_clusters: kube.#List & {$params: resource: {apiVersion: "rabbitmq.com/v1beta1", kind: "RabbitmqCluster"}}

if _clusters.$returns != _|_ {
	let C = _clusters.$returns
	let Items = [if C.err == _|_ if C.values != _|_ if C.values.items != _|_ for c in C.values.items {c}]
	_sets: {for i, c in Items {"\(i)": kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: {name: "\(c.metadata.name)-server", namespace: c.metadata.namespace}}}}}
	if len([for _, r in _sets if r.$returns != _|_ {r}]) == len(Items) {
		let Legacy = [for i, c in Items
			let S = _sets["\(i)"].$returns
			let Image = [
				if S.err == _|_ for k in S.value.spec.template.spec.containers if k.name == "rabbitmq" {k.image},
				if c.spec.image != _|_ if c.spec.image != "" {c.spec.image},
				"",
			][0]
			let V = (#Version & {image: Image}).out
			let L = [if c.metadata.labels != _|_ {c.metadata.labels}, {}][0]
			let Paused = [if L["rabbitmq.com/pauseReconciliation"] != _|_ {L["rabbitmq.com/pauseReconciliation"] == "true"}, false][0]
			if !Paused if V.legacy {
				"RabbitmqCluster \(c.metadata.namespace)/\(c.metadata.name) runs RabbitMQ \(V.text)"
			}]
		let Planned = [if context.planned != _|_ for p in context.planned if p == "pause-legacy" {p}]
		if len(Legacy) > 0 if len(Planned) == 0 {
			legacy: builtin.#Fail & {$params: message: "\(Legacy[0]), which operator 2.23 can't run (its startup probe needs RabbitMQ 4.2.4). Nothing was changed. Set migration.enabled=true with migration.pause-legacy on to keep it running untouched, then move it to a 4.4 cluster as the upgrading guide shows, or move it to 4.2.4 or later first"}
		}
	}
}

// #Version reads RabbitMQ's version from an image's tag, such as docker.io/bitnami/rabbitmq:3.10.14-debian-11-r1 or
// rabbitmq:4.2.4-management. One it can't read counts as legacy, since the new operator may not run it.
#Version: {
	image: string
	let Parts = strings.Split(strings.Split(image, "@")[0], "/")
	let Last = Parts[len(Parts)-1]
	let Tag = [if strings.Contains(Last, ":") {strings.Split(Last, ":")[1]}, ""][0]
	let M = [if Tag =~ "^[0-9]+[.][0-9]+[.][0-9]+" for n in regexp.FindSubmatch("^([0-9]+)[.]([0-9]+)[.]([0-9]+)", Tag)[1:] {strconv.Atoi(n)}]
	out: {
		known: len(M) == 3
		text: [if known {"\(M[0]).\(M[1]).\(M[2])"}, if image != "" {"of unknown version (\(image))"}, "of unknown version"][0]
		// || doesn't short-circuit, so an unknown version takes a branch of its own.
		legacy: [if !known {true}, if known {M[0] < 4 || (M[0] == 4 && (M[1] < 2 || (M[1] == 2 && M[2] < 4)))}][0]
	}
}
