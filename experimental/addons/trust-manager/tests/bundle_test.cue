import "vela/test"

_bundle: {
	definition: "trust-manager/v1alpha1/bundle"
	context: {name: "org-roots", namespace: "platform"}
}

"a Bundle named for the component, the public roots alone, to a ConfigMap in every namespace": test.#ComponentRender & _bundle & {
	parameter: defaultCAs: true
	expect: output: {
		apiVersion: "trust.cert-manager.io/v1alpha1"
		kind:       "Bundle"
		metadata: name: "org-roots"
		spec: {
			sources: [{useDefaultCAs: true}] @exact()
			target: {
				configMap: {key: "trust-bundle.pem"} @exact()
				secret?:            _|_
				namespaceSelector?: _|_
				additionalFormats?: _|_
			}
		} @exact()
	}
}

"sources in order: the public roots, then ConfigMaps, then Secrets, by name or by label": test.#ComponentRender & _bundle & {
	parameter: {
		defaultCAs: true
		configMaps: [{name: "org-roots-pem", key: "roots.pem"}, {selector: matchLabels: "trust.example.com/root": "true", includeAllKeys: true}]
		secrets: [{name: "org-ca", key: "ca.crt"}]
	}
	expect: output: spec: {
		sources: [
			{useDefaultCAs: true},
			{configMap: {name: "org-roots-pem", key: "roots.pem"} @exact()},
			{configMap: {selector: {matchLabels: "trust.example.com/root": "true"} @exact(), includeAllKeys: true} @exact()},
			{secret: {name: "org-ca", key: "ca.crt"} @exact()},
		] @exact()
	}
}

"a Secret source alone, without the public roots": test.#ComponentRender & _bundle & {
	parameter: secrets: [{name: "org-ca", key: "tls.crt"}]
	expect: output: spec: {
		sources: [{secret: {name: "org-ca", key: "tls.crt"}}] @exact()
	}
}

"a selector by expression": test.#ComponentRender & _bundle & {
	parameter: secrets: [{selector: matchExpressions: [{key: "trust.example.com/root", operator: "Exists"}], key: "ca.crt"}]
	expect: output: spec: {
		sources: [{secret: {selector: matchExpressions: [{key: "trust.example.com/root", operator: "Exists"}], key: "ca.crt"}}] @exact()
	}
}

"key names the entry the bundle is written under": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, key: "ca-certificates.crt"}
	expect: output: spec: target: configMap: key: "ca-certificates.crt"
}

"a Secret target in place of the ConfigMap": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, target: "secret"}
	expect: output: spec: target: {
		secret: {key: "trust-bundle.pem"} @exact()
		configMap?: _|_
	}
}

"namespaces narrows the namespaces it's written to": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, namespaces: matchLabels: trust: "org"}
	expect: output: spec: target: {
		namespaceSelector: {matchLabels: trust: "org"} @exact()
	}
}

"JKS and PKCS#12 copies beside the PEM, with no password of ours": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, jks: {}, pkcs12: {key: "truststore.p12"}}
	expect: output: spec: target: {
		additionalFormats: {
			jks: {key: "bundle.jks"} @exact()
			pkcs12: {key: "truststore.p12"} @exact()
		} @exact()
	}
}

"labels and annotations go on what it writes": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, labels: team: "platform", annotations: "example.com/owner": "platform"}
	expect: output: spec: target: {
		configMap: {
			key: "trust-bundle.pem"
			metadata: {
				labels: {team: "platform"} @exact()
				annotations: {"example.com/owner": "platform"} @exact()
			} @exact()
		} @exact()
	}
}

"refuses a Bundle with no source": test.#ComponentRender & _bundle & {
	parameter: {}
	expect: error: =~"no sources: switch on defaultCAs, or name a ConfigMap or Secret in trust-manager's trust namespace"
}

"refuses a source with both a name and a selector": test.#ComponentRender & _bundle & {
	parameter: configMaps: [{name: "a", selector: matchLabels: x: "y", key: "ca.crt"}]
	expect: error: =~"configMaps\\[0\\] has both a name and a selector: give one"
}

"refuses a source with neither a name nor a selector": test.#ComponentRender & _bundle & {
	parameter: secrets: [{key: "ca.crt"}]
	expect: error: =~"secrets\\[0\\] names nothing: give a name or a selector"
}

"refuses a source with neither a key nor includeAllKeys": test.#ComponentRender & _bundle & {
	parameter: secrets: [{name: "org-ca"}]
	expect: error: =~"secrets\\[0\\] needs a key, or includeAllKeys: true"
}

"refuses a source with both a key and includeAllKeys": test.#ComponentRender & _bundle & {
	parameter: configMaps: [{name: "a", key: "ca.crt", includeAllKeys: true}]
	expect: error: =~"configMaps\\[0\\] has a key and includeAllKeys: give one"
}

"refuses an empty selector, which would take every one in the trust namespace": test.#ComponentRender & _bundle & {
	parameter: secrets: [{selector: {}, includeAllKeys: true}]
	expect: error: =~"secrets\\[0\\] has an empty selector, which would take every Secret in the trust namespace"
}

"refuses a JKS or PKCS#12 key the PEM already uses": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, jks: key: "trust-bundle.pem"}
	expect: error: =~"jks.key trust-bundle.pem is the key the PEM bundle is written under: give it another"
}

"refuses a PKCS#12 key the PEM already uses": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, pkcs12: key: "trust-bundle.pem"}
	expect: error: =~"pkcs12.key trust-bundle.pem is the key the PEM bundle is written under: give it another"
}

"refuses the same key for JKS and PKCS#12": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, jks: key: "bundle", pkcs12: key: "bundle"}
	expect: error: =~"jks and pkcs12 both write bundle: give them different keys"
}

"refuses a key a ConfigMap can't hold": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, key: "trust bundle.pem"}
	expect: error: =~"trust bundle.pem"
}

// No certificate data of any kind: trust-manager reads every source itself, so none passes through the Application.
"has no inLine source and no password": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, jks: {}, pkcs12: {}}
	expect: output: spec: {
		sources: [{inLine?: _|_}]
		target: additionalFormats: {
			jks: password?:    _|_
			pkcs12: password?: _|_
		}
	}
}

"refuses an inLine source, so no certificate is written into the Application": test.#ComponentRender & _bundle & {
	parameter: {defaultCAs: true, inLine: "-----BEGIN CERTIFICATE-----"}
	expect: error: =~"inLine"
}

_synced: {
	_gen: *2 | int
	metadata: {name: "org-roots", generation: _gen}
	spec: {
		sources: [{useDefaultCAs: true}, {secret: {name: "org-ca", key: "ca.crt"}}]
		target: configMap: key: "trust-bundle.pem"
	}
	status: {
		defaultCAVersion: "trust-pkg-debian-trixie:20250419-deb13u1.1"
		conditions: [{type: "Synced", status: "True", reason: "Synced", message: "Successfully synced Bundle to all namespaces", observedGeneration: 2, lastTransitionTime: "2026-12-15T10:00:00Z"}]
	}
}

"healthy once trust-manager has synced the latest generation everywhere": test.#ComponentStatus & _bundle & {
	parameter: {defaultCAs: true, secrets: [{name: "org-ca", key: "ca.crt"}]}
	observed: output: _synced
	expect: {
		healthy: true
		message: "Synced to ConfigMap org-roots, key trust-bundle.pem, in every namespace"
		details: {
			target:           "ConfigMap org-roots"
			key:              "trust-bundle.pem"
			namespaces:       "all"
			sources:          "2"
			defaultCAVersion: "trust-pkg-debian-trixie:20250419-deb13u1.1"
		} @exact()
	}
}

"names the selected namespaces and a Secret target": test.#ComponentStatus & _bundle & {
	parameter: {secrets: [{name: "org-ca", key: "ca.crt"}], target: "secret", namespaces: matchLabels: trust: "org"}
	observed: output: {
		metadata: {name: "org-roots", generation: 1}
		spec: {
			sources: [{secret: {name: "org-ca", key: "ca.crt"}}]
			target: {secret: key: "trust-bundle.pem", namespaceSelector: matchLabels: trust: "org"}
		}
		status: conditions: [{type: "Synced", status: "True", reason: "Synced", message: "Successfully synced Bundle to namespaces that match this label selector: trust=org", observedGeneration: 1}]
	}
	expect: {
		healthy: true
		message: "Synced to Secret org-roots, key trust-bundle.pem, in namespaces matching its selector"
		details: {target: "Secret org-roots", namespaces: "selected", sources: "1"}
	}
}

"syncing while trust-manager hasn't seen the latest change": test.#ComponentStatus & _bundle & {
	parameter: defaultCAs: true
	observed: output: _synced & {_gen: 3}
	expect: {
		healthy: false
		message: "Syncing the latest change"
	}
}

"waiting with no status, as on a cluster without trust-manager": test.#ComponentStatus & _bundle & {
	parameter: defaultCAs: true
	observed: output: {metadata: {name: "org-roots", generation: 1}, spec: target: configMap: key: "trust-bundle.pem"}
	expect: {
		healthy: false
		message: "Waiting for trust-manager on this cluster to sync it"
	}
}

"a missing source names where trust-manager looks": test.#ComponentStatus & _bundle & {
	parameter: secrets: [{name: "org-ca", key: "ca.crt"}]
	observed: output: {
		metadata: {name: "org-roots", generation: 1}
		spec: target: configMap: key: "trust-bundle.pem"
		status: conditions: [{type: "Synced", status: "False", reason: "SourceNotFound", message: "Bundle source was not found: failed to retrieve bundle from source: Secret \"org-ca\" not found", observedGeneration: 1}]
	}
	expect: {
		healthy: false
		message: "Bundle source was not found: failed to retrieve bundle from source: Secret \"org-ca\" not found. Sources are read from trust-manager's trust namespace, the addon's trustNamespace (cert-manager unless set): check the ConfigMap or Secret is there, with the key"
	}
}

"a Secret target needs the addon to allow it": test.#ComponentStatus & _bundle & {
	parameter: {defaultCAs: true, target: "secret"}
	observed: output: {
		metadata: {name: "org-roots", generation: 1}
		spec: target: secret: key: "trust-bundle.pem"
		status: conditions: [{type: "Synced", status: "False", reason: "SecretTargetsDisabled", message: "Bundle has Secret targets but the feature is disabled", observedGeneration: 1}]
	}
	expect: {
		healthy: false
		message: "Bundle has Secret targets but the feature is disabled. Add org-roots to the trust-manager addon's secretTargets"
	}
}

"any other failure passes trust-manager's message on": test.#ComponentStatus & _bundle & {
	parameter: defaultCAs: true
	observed: output: {
		metadata: {name: "org-roots", generation: 1}
		spec: target: configMap: key: "trust-bundle.pem"
		status: conditions: [{type: "Synced", status: "False", reason: "SyncConfigMapTargetFailed", message: "Failed to sync bundle ConfigMap to namespace \"shop\": forbidden", observedGeneration: 1}]
	}
	expect: {
		healthy: false
		message: "Failed to sync bundle ConfigMap to namespace \"shop\": forbidden"
	}
}
