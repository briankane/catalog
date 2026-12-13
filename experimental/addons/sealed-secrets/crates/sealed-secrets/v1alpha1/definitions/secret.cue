import (
	"list"
	"regexp"
)

secret: {
	type:        "component"
	alias:       "Sealed Secret"
	description: "A SealedSecret: values sealed with kubeseal, which the sealed-secrets controller on the cluster unseals into a Secret of the same name, so only ciphertext sits in the Application."
	attributes: {
		workload: {
			definition: {
				apiVersion: "bitnami.com/v1alpha1"
				kind:       "SealedSecret"
			}
			type: "sealedsecrets.bitnami.com"
		}
		status: {
			// The controller writes one Synced condition, with its error as the message, and the generation it
			// unsealed.
			healthPolicy: #"""
				_synced: [for c in *context.output.status.conditions | [] if c.type == "Synced" && c.status == "True" {c}]
				_seen: *context.output.status.observedGeneration | -1
				_gen: *context.output.metadata.generation | 0
				isHealth: len(_synced) > 0 && _seen == _gen
				"""#
			customStatus: #"""
				import "strings"

				_name: *context.output.metadata.name | ""
				_ns: *context.output.metadata.namespace | ""
				_scope: *parameter.scope | "strict"
				_c: [for c in *context.output.status.conditions | [] if c.type == "Synced" {c}]
				_seen: *context.output.status.observedGeneration | -1
				_gen: *context.output.metadata.generation | 0
				_n: len([for k, _ in *context.output.spec.encryptedData | {} {k}])
				_why: [for c in _c if c.status == "False" {*c.message | "the controller couldn't unseal it"}]
				_hint: [
					for w in _why if strings.Contains(w, "no key could decrypt") {
						". It was sealed for another name, namespace or cluster, or another scope: reseal it with kubeseal for \(_name) in \(_ns), scope \(_scope)"
					},
					for w in _why if strings.Contains(w, "is not managed by SealedSecret") {
						". To hand it over, annotate that Secret sealedsecrets.bitnami.com/managed=true, then restart the sealed-secrets controller, which retries only on a change"
					},
					"",
				][0]
				message: [
					if len(_c) == 0 {"Waiting for the sealed-secrets controller on this cluster to unseal it"},
					for w in _why {"\(w)\(_hint)"},
					if _seen != _gen {"Unsealing the latest change"},
					"Unsealed into Secret \(_name), with \(_n) \([if _n == 1 {"key"}, "keys"][0])",
				][0]
				"""#
			details: #"""
				import (
					"list"
					"strings"
				)

				$synced: [for c in *context.output.status.conditions | [] if c.type == "Synced" && c.status == "True" && c.lastUpdateTime != _|_ {c.lastUpdateTime}]
				secret: *context.output.metadata.name | ""
				keys: strings.Join(list.SortStrings([for k, _ in *context.output.spec.encryptedData | {} {k}]), ",")
				scope: *parameter.scope | "strict"
				if len($synced) > 0 {synced: $synced[0]}
				"""#
		}
	}
}

template: {
	let Scope = {
		strict: {}
		"namespace-wide": {"sealedsecrets.bitnami.com/namespace-wide": "true"}
		"cluster-wide": {"sealedsecrets.bitnami.com/cluster-wide": "true"}
	}[parameter.scope]
	let SecretAnnotations = {
		Scope
		if parameter.annotations != _|_ {parameter.annotations}
		if parameter.keepSecret {"sealedsecrets.bitnami.com/skip-set-owner-references": "true"}
	}

	output: {
		apiVersion: "bitnami.com/v1alpha1"
		kind:       "SealedSecret"
		metadata: {
			name: *parameter.secretName | context.name
			// The controller reads the scope from the SealedSecret's own annotations.
			if len(Scope) > 0 {annotations: Scope}
		}
		spec: {
			encryptedData: parameter.encryptedData
			template: {
				metadata: {
					if parameter.labels != _|_ {labels: parameter.labels}
					if len(SecretAnnotations) > 0 {annotations: SecretAnnotations}
				}
				type: parameter.type
				if parameter.immutable != _|_ {immutable: parameter.immutable}
				if parameter.templateData != _|_ {data: parameter.templateData}
			}
		}
	}

	_keys: [for k, _ in parameter.encryptedData {k}]
	// A Go template reads a decrypted value as {{ .key }} or {{ index . "key" }}.
	_reads: {
		for k, t in *parameter.templateData | {} {
			let Blocks = [if t =~ #"\{\{"# for b in regexp.FindAll(#"\{\{[^}]*\}\}"#, t, -1) {b}]
			(k): [
				for b in Blocks if b =~ #"(^|[^\w\])"])\.[A-Za-z_]"# for m in regexp.FindAllSubmatch(#"(?:^|[^\w\])"])\.([A-Za-z_]\w*)"#, b, -1) {m[1]},
				for b in Blocks if b =~ #"index\s+\.\s+""# for m in regexp.FindAllSubmatch(#"index\s+\.\s+"([^"]+)""#, b, -1) {m[1]},
			]
		}
	}
	errs: [
		if len(_keys) == 0 {"encryptedData is empty: seal at least one value with kubeseal"},
		for k in _keys if k !~ "^[-._a-zA-Z0-9]+$" {"encryptedData key \"\(k)\" isn't a valid Secret key: use letters, digits, -, _ and ."},
		for k, rs in _reads for r in rs if !list.Contains(_keys, r) {"templateData \(k) reads \(r), which encryptedData hasn't got: the controller would write it empty"},
	]

	parameter: {
		// +usage=The sealed values, each key as the Secret will hold it and its value as kubeseal printed it. Seal one with `echo -n VALUE | kubeseal --raw --namespace NAMESPACE --name NAME`, or a whole Secret with `kubeseal -o yaml < secret.yaml` and copy its spec.encryptedData. Only ciphertext goes here: nothing in the Application can be read without the cluster's key
		// +ui:label=Encrypted Data
		encryptedData: [string]: =~"^[A-Za-z0-9+/]+={0,2}$"
		// +usage=Name of the SealedSecret and of the Secret it unseals into. Default: the component's name. With scope strict it must be the name the values were sealed for
		// +ui:label=Secret Name
		// +ui:placeholder=db-credentials
		secretName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The scope the values were sealed with, which must match kubeseal's --scope: strict binds them to this name and namespace, namespace-wide to the namespace under any name, cluster-wide to any name and namespace. Default: strict
		// +ui:label=Scope
		// +ui:optionLabel=strict:Strict (this name and namespace)
		// +ui:optionLabel=namespace-wide:Namespace-wide (any name in this namespace)
		// +ui:optionLabel=cluster-wide:Cluster-wide (any name and namespace)
		scope: *"strict" | "namespace-wide" | "cluster-wide"
		// +usage=The Secret's type. Default: Opaque
		// +ui:label=Type
		// +ui:placeholder=Opaque
		type: *"Opaque" | "kubernetes.io/dockerconfigjson" | "kubernetes.io/tls" | "kubernetes.io/basic-auth" | "kubernetes.io/ssh-auth" | string
		// +usage=Labels on the Secret
		// +ui:advanced
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=Annotations on the Secret
		// +ui:advanced
		// +ui:label=Annotations
		annotations?: [string]: string
		// +usage=Make the Secret immutable: Kubernetes then refuses every change to its data, so a new value needs a new secretName
		// +ui:advanced
		// +ui:label=Immutable
		immutable?: bool
		// +usage=More keys on the Secret, each a Go template over the decrypted values, read as {{ .username }} or {{ index . "db-password" }}, such as a connection URL built from a user and a password. Each value it reads must be in encryptedData
		// +ui:advanced
		// +ui:label=Template Data
		// +ui:type=YAML
		templateData?: [string]: string
		// +usage=Keep the Secret when the component goes: the controller leaves the SealedSecret off its owners, so Kubernetes doesn't delete it with it
		// +ui:advanced
		// +ui:label=Keep Secret
		keepSecret: *false | bool
	}
}
