import "vela/test"

_secret: {
	definition: "../crates/sealed-secrets/v1alpha1/definitions/secret"
	context: {name: "db-credentials", namespace: "shop"}
}

// What kubeseal writes for one value: RSA-OAEP over a session key, then the value under it, base64 encoded.
_cipher:  "AgBy3i4OJSWK+PiTySYZZA9rO43cGDEq7xh2KsdgPLvYXfBK0Ywh35DuoqKSwWt2tnpkIdJ6ex0Nvar1F3mQhbEkLM5nDlqYCt7uLHRBbtDV5EC3QD="
_cipher2: "AgAWx8Ij3FcqU5rKzpH1lXuoFQ6YyjaIBvtR8tq0g2fzWdN4cKb2Pvwy+eHr7Jm9aDs1o5iLtUZQXyM0O3n6gVhEkR="

"a strict SealedSecret named for the component, its namespace left to the Application": test.#ComponentRender & _secret & {
	parameter: encryptedData: {username: _cipher, password: _cipher2}
	expect: output: {
		apiVersion: "bitnami.com/v1alpha1"
		kind:       "SealedSecret"
		// The test harness stamps the namespace; the definition writes none.
		metadata: {
			name: "db-credentials"
			annotations: {
				"sealedsecrets.bitnami.com/namespace-wide"?: _|_
				"sealedsecrets.bitnami.com/cluster-wide"?:   _|_
			}
		}
		spec: {
			encryptedData: {username: _cipher, password: _cipher2} @exact()
			template: {
				type: "Opaque"
				metadata: {
					name?:        _|_
					namespace?:   _|_
					labels?:      _|_
					annotations?: _|_
				}
				immutable?: _|_
				data?:      _|_
			}
		} @exact()
	}
}

"secretName names the SealedSecret and the Secret it writes": test.#ComponentRender & _secret & {
	parameter: {encryptedData: password: _cipher, secretName: "orders-db"}
	expect: output: metadata: name: "orders-db"
}

"refuses a secretName Kubernetes can't take": test.#ComponentRender & _secret & {
	parameter: {encryptedData: password: _cipher, secretName: "Orders_DB"}
	expect: error: =~"Orders_DB"
}

"namespace-wide writes its annotation on the SealedSecret and on the Secret": test.#ComponentRender & _secret & {
	parameter: {encryptedData: password: _cipher, scope: "namespace-wide"}
	expect: output: {
		metadata: annotations: {"sealedsecrets.bitnami.com/namespace-wide": "true"} @exact()
		spec: template: metadata: annotations: {"sealedsecrets.bitnami.com/namespace-wide": "true"} @exact()
	}
}

"cluster-wide writes its annotation on the SealedSecret and on the Secret": test.#ComponentRender & _secret & {
	parameter: {encryptedData: password: _cipher, scope: "cluster-wide"}
	expect: output: {
		metadata: annotations: {"sealedsecrets.bitnami.com/cluster-wide": "true"} @exact()
		spec: template: metadata: annotations: {"sealedsecrets.bitnami.com/cluster-wide": "true"} @exact()
	}
}

"refuses a scope the controller doesn't know": test.#ComponentRender & _secret & {
	parameter: {encryptedData: password: _cipher, scope: "global"}
	expect: error: =~"global"
}

"type, labels, annotations and immutable go on the Secret": test.#ComponentRender & _secret & {
	parameter: {
		encryptedData: ".dockerconfigjson": _cipher
		type: "kubernetes.io/dockerconfigjson"
		labels: team: "shop"
		annotations: "reloader.stakater.com/match": "true"
		immutable: true
	}
	expect: output: spec: template: {
		type:      "kubernetes.io/dockerconfigjson"
		immutable: true
		metadata: {
			labels: {team: "shop"} @exact()
			annotations: {"reloader.stakater.com/match": "true"} @exact()
		}
	}
}

"a type of the user's own passes through": test.#ComponentRender & _secret & {
	parameter: {encryptedData: token: _cipher, type: "example.com/api-token"}
	expect: output: spec: template: type: "example.com/api-token"
}

"templateData builds keys from the decrypted ones": test.#ComponentRender & _secret & {
	parameter: {
		encryptedData: {username: _cipher, password: _cipher2}
		templateData: url: "postgres://{{ .username }}:{{ index . \"password\" }}@db.shop:5432/orders"
	}
	expect: output: spec: template: data: {url: "postgres://{{ .username }}:{{ index . \"password\" }}@db.shop:5432/orders"} @exact()
}

"keepSecret leaves the Secret without an owner, so it outlives the component": test.#ComponentRender & _secret & {
	parameter: {encryptedData: password: _cipher, keepSecret: true, scope: "namespace-wide"}
	expect: output: {
		metadata: annotations: {"sealedsecrets.bitnami.com/namespace-wide": "true"} @exact()
		spec: template: metadata: annotations: {
			"sealedsecrets.bitnami.com/namespace-wide":              "true"
			"sealedsecrets.bitnami.com/skip-set-owner-references": "true"
		} @exact()
	}
}

"refuses an empty encryptedData": test.#ComponentRender & _secret & {
	parameter: encryptedData: {}
	expect: error: =~"encryptedData is empty: seal at least one value with kubeseal"
}

"refuses a key name a Secret can't hold": test.#ComponentRender & _secret & {
	parameter: encryptedData: "db password": _cipher
	expect: error: =~"encryptedData key \"db password\" isn't a valid Secret key: use letters, digits, -, _ and \\."
}

"refuses a value that isn't base64, such as a plaintext": test.#ComponentRender & _secret & {
	parameter: encryptedData: password: "hunter2!"
	expect: error: =~"encryptedData"
}

"refuses templateData reading a key encryptedData hasn't got": test.#ComponentRender & _secret & {
	parameter: {
		encryptedData: password: _cipher
		templateData: url: "postgres://{{ .username }}:{{ .password }}@db"
	}
	expect: error: =~"templateData url reads username, which encryptedData hasn't got: the controller would write it empty"
}

"refuses templateData reading a missing key by index": test.#ComponentRender & _secret & {
	parameter: {
		encryptedData: password: _cipher
		templateData: dsn: "{{ index . \"db-user\" }}"
	}
	expect: error: =~"templateData dsn reads db-user, which encryptedData hasn't got"
}

"healthy once the controller has unsealed the latest generation": test.#ComponentStatus & _secret & {
	parameter: encryptedData: {username: _cipher, password: _cipher2}
	observed: output: {
		metadata: {name: "db-credentials", namespace: "shop", generation: 2}
		spec: encryptedData: {username: _cipher, password: _cipher2}
		status: {
			observedGeneration: 2
			conditions: [{type: "Synced", status: "True", lastUpdateTime: "2026-12-13T10:00:00Z", lastTransitionTime: "2026-12-13T09:00:00Z"}]
		}
	}
	expect: {
		healthy: true
		message: "Unsealed into Secret db-credentials, with 2 keys"
		details: {secret: "db-credentials", keys: "password,username", scope: "strict", synced: "2026-12-13T10:00:00Z"} @exact()
	}
}

"one key reads in the singular": test.#ComponentStatus & _secret & {
	parameter: {encryptedData: password: _cipher, scope: "cluster-wide"}
	observed: output: {
		metadata: {name: "db-credentials", namespace: "shop", generation: 1}
		spec: encryptedData: password: _cipher
		status: {observedGeneration: 1, conditions: [{type: "Synced", status: "True", lastUpdateTime: "2026-12-13T10:00:00Z"}]}
	}
	expect: {
		healthy: true
		message: "Unsealed into Secret db-credentials, with 1 key"
		details: scope: "cluster-wide"
	}
}

"unhealthy with the controller's message and what usually causes it when no key decrypts": test.#ComponentStatus & {
	definition: _secret.definition
	context: {name: "db-credentials", namespace: "other"}
	parameter: encryptedData: password: _cipher
	observed: output: {
		metadata: {name: "db-credentials", namespace: "other", generation: 1}
		spec: encryptedData: password: _cipher
		status: {observedGeneration: 1, conditions: [{type: "Synced", status: "False", message: "no key could decrypt secret (password)", lastUpdateTime: "2026-12-13T10:00:00Z"}]}
	}
	expect: {
		healthy: false
		message: "no key could decrypt secret (password). It was sealed for another name, namespace or cluster, or another scope: reseal it with kubeseal for db-credentials in other, scope strict"
		details: {secret: "db-credentials", keys: "password", scope: "strict"}
	}
}

"unhealthy over an existing Secret it doesn't own, saying how to hand it over": test.#ComponentStatus & _secret & {
	parameter: encryptedData: password: _cipher
	observed: output: {
		metadata: {name: "db-credentials", namespace: "shop", generation: 1}
		spec: encryptedData: password: _cipher
		status: {observedGeneration: 1, conditions: [{type: "Synced", status: "False", message: "Resource \"db-credentials\" already exists and is not managed by SealedSecret"}]}
	}
	expect: {
		healthy: false
		message: "Resource \"db-credentials\" already exists and is not managed by SealedSecret. To hand it over, annotate that Secret sealedsecrets.bitnami.com/managed=true, then restart the sealed-secrets controller, which retries only on a change"
	}
}

"waiting with no status: no controller has seen it": test.#ComponentStatus & _secret & {
	parameter: encryptedData: password: _cipher
	observed: output: {
		metadata: {name: "db-credentials", namespace: "shop", generation: 1}
		spec: encryptedData: password: _cipher
	}
	expect: {
		healthy: false
		message: "Waiting for the sealed-secrets controller on this cluster to unseal it"
		details: {secret: "db-credentials", keys: "password", scope: "strict", synced?: _|_}
	}
}

"not healthy until the controller catches up with a change": test.#ComponentStatus & _secret & {
	parameter: encryptedData: password: _cipher2
	observed: output: {
		metadata: {name: "db-credentials", namespace: "shop", generation: 3}
		spec: encryptedData: password: _cipher2
		status: {observedGeneration: 2, conditions: [{type: "Synced", status: "True", lastUpdateTime: "2026-12-13T10:00:00Z"}]}
	}
	expect: {
		healthy: false
		message: "Unsealing the latest change"
	}
}
