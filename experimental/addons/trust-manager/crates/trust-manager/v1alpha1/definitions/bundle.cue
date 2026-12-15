bundle: {
	type:        "component"
	alias:       "Trust Bundle"
	description: "A trust-manager Bundle: CA certificates from ConfigMaps and Secrets in trust-manager's trust namespace, and the public roots if asked, written as one PEM bundle into a ConfigMap of the same name in every namespace, or those picked."
	attributes: {
		workload: {
			definition: {
				apiVersion: "trust.cert-manager.io/v1alpha1"
				kind:       "Bundle"
			}
			type: "bundles.trust.cert-manager.io"
		}
		status: {
			// trust-manager writes one Synced condition, with the generation it synced.
			healthPolicy: #"""
				_gen: *context.output.metadata.generation | 0
				_synced: [for c in *context.output.status.conditions | [] if c.type == "Synced" && c.status == "True" && (*c.observedGeneration | -1) == _gen {c}]
				isHealth: len(_synced) > 0
				"""#
			customStatus: #"""
				_name: *context.output.metadata.name | ""
				_gen: *context.output.metadata.generation | 0
				_target: *context.output.spec.target | {}
				_kind: [if _target.secret != _|_ {"Secret"}, "ConfigMap"][0]
				_key: [if _target.secret != _|_ {*_target.secret.key | ""}, *_target.configMap.key | ""][0]
				_where: [if _target.namespaceSelector != _|_ {"in namespaces matching its selector"}, "in every namespace"][0]
				_c: [for c in *context.output.status.conditions | [] if c.type == "Synced" {c}]
				_hints: {
					SourceNotFound: ". Sources are read from trust-manager's trust namespace, the addon's trustNamespace (cert-manager unless set): check the ConfigMap or Secret is there, with the key"
					SecretTargetsDisabled: ". Add \(_name) to the trust-manager addon's secretTargets"
				}
				_why: [for c in _c if c.status == "False" {
					"\(*c.message | "trust-manager couldn't sync it")\([if _hints[*c.reason | ""] != _|_ {_hints[c.reason]}, ""][0])"
				}]
				_seen: [for c in _c {*c.observedGeneration | -1}]
				message: [
					if len(_c) == 0 {"Waiting for trust-manager on this cluster to sync it"},
					for w in _why {w},
					for s in _seen if s != _gen {"Syncing the latest change"},
					"Synced to \(_kind) \(_name), key \(_key), \(_where)",
				][0]
				"""#
			details: #"""
				_target: *context.output.spec.target | {}
				target: "\([if _target.secret != _|_ {"Secret"}, "ConfigMap"][0]) \(*context.output.metadata.name | "")"
				key: [if _target.secret != _|_ {*_target.secret.key | ""}, *_target.configMap.key | ""][0]
				namespaces: [if _target.namespaceSelector != _|_ {"selected"}, "all"][0]
				sources: "\(len(*context.output.spec.sources | []))"
				if context.output.status.defaultCAVersion != _|_ {
					defaultCAVersion: context.output.status.defaultCAVersion
				}
				"""#
		}
	}
}

template: {
	let Sources = [
		if parameter.defaultCAs {useDefaultCAs: true},
		for s in *parameter.configMaps | [] {configMap: s},
		for s in *parameter.secrets | [] {secret: s},
	]
	let Meta = {
		if parameter.labels != _|_ {labels: parameter.labels}
		if parameter.annotations != _|_ {annotations: parameter.annotations}
	}
	let Target = {
		key: parameter.key
		if len(Meta) > 0 {metadata: Meta}
	}

	output: {
		apiVersion: "trust.cert-manager.io/v1alpha1"
		kind:       "Bundle"
		metadata: name: context.name
		spec: {
			sources: Sources
			target: {
				if parameter.target == "configMap" {configMap: Target}
				if parameter.target == "secret" {secret: Target}
				if parameter.namespaces != _|_ {namespaceSelector: parameter.namespaces}
				if parameter.jks != _|_ || parameter.pkcs12 != _|_ {
					additionalFormats: {
						if parameter.jks != _|_ {jks: key: parameter.jks.key}
						if parameter.pkcs12 != _|_ {pkcs12: key: parameter.pkcs12.key}
					}
				}
			}
		}
	}

	let Lists = {
		configMaps: [for s in *parameter.configMaps | [] {s}]
		secrets: [for s in *parameter.secrets | [] {s}]
	}
	let Kinds = {configMaps: "ConfigMap", secrets: "Secret"}
	errs: [
		if parameter.inLine != _|_ {
			"inLine isn't offered: a certificate written here lands in the Application and its records. Put it in a ConfigMap in trust-manager's trust namespace and name that"
		},
		if len(Sources) == 0 {
			"no sources: switch on defaultCAs, or name a ConfigMap or Secret in trust-manager's trust namespace"
		},
		for l, ss in Lists for i, s in ss if s.name != _|_ && s.selector != _|_ {"\(l)[\(i)] has both a name and a selector: give one"},
		for l, ss in Lists for i, s in ss if s.name == _|_ && s.selector == _|_ {"\(l)[\(i)] names nothing: give a name or a selector"},
		for l, ss in Lists for i, s in ss if s.key == _|_ && (*s.includeAllKeys | false) == false {"\(l)[\(i)] needs a key, or includeAllKeys: true"},
		for l, ss in Lists for i, s in ss if s.key != _|_ && (*s.includeAllKeys | false) {"\(l)[\(i)] has a key and includeAllKeys: give one"},
		for l, ss in Lists for i, s in ss if s.selector != _|_ if len(*s.selector.matchLabels | {}) == 0 && len(*s.selector.matchExpressions | []) == 0 {
			"\(l)[\(i)] has an empty selector, which would take every \(Kinds[l]) in the trust namespace"
		},
		if parameter.jks != _|_ if parameter.jks.key == parameter.key {
			"jks.key \(parameter.key) is the key the PEM bundle is written under: give it another"
		},
		if parameter.pkcs12 != _|_ if parameter.pkcs12.key == parameter.key {
			"pkcs12.key \(parameter.key) is the key the PEM bundle is written under: give it another"
		},
		if parameter.jks != _|_ && parameter.pkcs12 != _|_ if parameter.jks.key == parameter.pkcs12.key {
			"jks and pkcs12 both write \(parameter.jks.key): give them different keys"
		},
	]

	#Selector: {
		// +usage=Labels it must have
		// +ui:label=Match Labels
		matchLabels?: [string]: string
		// +usage=Label rules it must meet
		// +ui:label=Match Expressions
		matchExpressions?: [...{
			// +usage=Label to match
			key: string
			// +usage=How the label is matched
			operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
			// +usage=Values for In and NotIn
			values?: [...string]
		}]
	}

	#Source: {
		// +usage=Name of the object in trust-manager's trust namespace. Give a name or a selector
		// +ui:label=Name
		// +ui:placeholder=org-roots
		name?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=Labels picking every matching object in the trust namespace, in place of a name
		// +ui:label=Selector
		selector?: #Selector
		// +usage=Key holding the PEM certificates, such as ca.crt. Give a key or includeAllKeys
		// +ui:label=Key
		// +ui:placeholder=ca.crt
		key?: =~"^[-._a-zA-Z0-9]+$"
		// +usage=Take the certificates in every key, in place of one
		// +ui:label=Include All Keys
		includeAllKeys?: bool
	}

	parameter: {
		// +usage=Take in the public CA roots trust-manager ships (the ones Debian trusts), for apps that also reach the internet. Needs the addon's Public CA Roots on
		// +ui:label=Public CA Roots
		defaultCAs: *false | bool
		// +usage=ConfigMaps in trust-manager's trust namespace (cert-manager by default) holding CA certificates, by name or by labels
		// +ui:label=ConfigMaps
		// +ui:itemLabel=name
		configMaps?: [...#Source]
		// +usage=Secrets in trust-manager's trust namespace holding CA certificates, such as the key pair a cert-manager CA ClusterIssuer signs with (key ca.crt or tls.crt). trust-manager reads only the certificates
		// +ui:label=Secrets
		// +ui:itemLabel=name
		secrets?: [...#Source]
		// +usage=Key the PEM bundle is written under. Default: trust-bundle.pem
		// +ui:label=Key
		// +ui:placeholder=trust-bundle.pem
		key: *"trust-bundle.pem" | =~"^[-._a-zA-Z0-9]+$"
		// +usage=Write the bundle into a ConfigMap, or a Secret, named after this component in each namespace. A Secret needs its name in the trust-manager addon's secretTargets
		// +ui:label=Target
		// +ui:optionLabel=configMap:ConfigMap
		// +ui:optionLabel=secret:Secret
		target: *"configMap" | "secret"
		// +usage=Write it only into namespaces with these labels. Leave empty for every namespace
		// +ui:label=Namespaces
		namespaces?: #Selector
		// +usage=Also write a JKS trust store, for Java apps. Its password is trust-manager's default, changeit: a trust store holds public certificates only
		// +ui:advanced
		// +ui:label=JKS
		jks?: {
			// +usage=Key the JKS store is written under. Default: bundle.jks
			// +ui:label=Key
			key: *"bundle.jks" | =~"^[-._a-zA-Z0-9]+$"
		}
		// +usage=Also write a PKCS#12 trust store, with no password
		// +ui:advanced
		// +ui:label=PKCS#12
		pkcs12?: {
			// +usage=Key the PKCS#12 store is written under. Default: bundle.p12
			// +ui:label=Key
			key: *"bundle.p12" | =~"^[-._a-zA-Z0-9]+$"
		}
		// +usage=Labels on each ConfigMap or Secret it writes
		// +ui:advanced
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=Annotations on each ConfigMap or Secret it writes
		// +ui:advanced
		// +ui:label=Annotations
		annotations?: [string]: string
	}
}
