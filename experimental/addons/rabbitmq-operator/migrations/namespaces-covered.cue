import (
	"regexp"
	"strconv"
	"strings"
	"vela/builtin"
	"vela/kube"
)

parameter: {}

_clusters: kube.#List & {$params: resource: {apiVersion: "rabbitmq.com/v1beta1", kind: "RabbitmqCluster"}}

// The CRD isn't there on a first install, and "*" covers every namespace.
if context.everywhere == false if _clusters.$returns != _|_ if _clusters.$returns.err == _|_ {
	let C = _clusters.$returns
	let Outside = [if C.values != _|_ if C.values.items != _|_ for c in C.values.items
		if len([for n in context.watched if n == c.metadata.namespace {n}]) == 0
		let L = [if c.metadata.labels != _|_ {c.metadata.labels}, {}][0]
		if [if L["rabbitmq.com/pauseReconciliation"] != _|_ {L["rabbitmq.com/pauseReconciliation"] != "true"}, true][0] {c}]
	_sets: {for i, c in Outside {"\(i)": kube.#Read & {$params: value: {apiVersion: "apps/v1", kind: "StatefulSet", metadata: {name: "\(c.metadata.name)-server", namespace: c.metadata.namespace}}}}}
	if len([for _, r in _sets if r.$returns != _|_ {r}]) == len(Outside) {
		let Orphaned = [for i, c in Outside
			let S = _sets["\(i)"].$returns
			let Image = [
				if S.err == _|_ for k in S.value.spec.template.spec.containers if k.name == "rabbitmq" {k.image},
				if c.spec.image != _|_ if c.spec.image != "" {c.spec.image},
				"",
			][0]
			// One the operator can't run isn't one this would orphan.
			if !(#Version & {image: Image}).out.legacy {"\(c.metadata.namespace)/\(c.metadata.name)"}]
		if len(Orphaned) > 0 {
			orphaned: builtin.#Fail & {$params: message: "RabbitmqCluster \(strings.Join(Orphaned, ", ")) sits in a namespace namespaces doesn't list, so the operators wouldn't manage it. Nothing was changed. Add its namespace to namespaces, or move it first"}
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
