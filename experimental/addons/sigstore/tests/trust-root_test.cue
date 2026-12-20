import (
	"encoding/base64"
	"strings"
	"vela/test"
)

_t: {
	definition: "sigstore/v1alpha1/trust-root"
	context: {name: "internal-sigstore", appName: "image-policies", namespace: *"vela-system" | string, appNamespace: *"vela-system" | string}
}

_root: "{\"signed\": {\"_type\": \"root\"}}"

"a TUF mirror, its root given as JSON and stored as base64": test.#ComponentRender & _t & {
	parameter: source: mirror: {url: "https://tuf.internal", root: _root}
	expect: output: {
		apiVersion: "policy.sigstore.dev/v1alpha1"
		kind:       "TrustRoot"
		metadata: name: "internal-sigstore"
		spec: {remote: {mirror: "https://tuf.internal", root: base64.Encode(null, _root)} @exact()} @exact()
	}
}

"a root already in base64 is kept": test.#ComponentRender & _t & {
	parameter: source: mirror: {url: "https://tuf.internal", root: "eyJzaWduZWQiOiB7fX0="}
	expect: output: spec: remote: root: "eyJzaWduZWQiOiB7fX0="
}

"a TUF repository copied in": test.#ComponentRender & _t & {
	parameter: source: repository: {root: _root, mirrorFS: "H4sIAAAAAAAA", targets: "targets"}
	expect: output: {
		spec: {repository: {root: base64.Encode(null, _root), mirrorFS: "H4sIAAAAAAAA", targets: "targets"} @exact()} @exact()
	}
}

"the keys of a private Sigstore": test.#ComponentRender & _t & {
	parameter: source: keys: {
		certificateAuthorities: [{subject: {organization: "acme", commonName: "fulcio"}, uri: "https://fulcio.internal", certChain: "LS0tLS1CRUdJTg=="}]
		tLogs: [{baseURL: "https://rekor.internal", publicKey: "LS0tLS1CRUdJTg=="}]
		ctLogs: [{baseURL: "https://ctlog.internal", hashAlgorithm: "sha-384", publicKey: "LS0tLS1CRUdJTg=="}]
	}
	expect: output: spec: {
		sigstoreKeys: {
			certificateAuthorities: [{subject: {organization: "acme", commonName: "fulcio"}, uri: "https://fulcio.internal", certChain: "LS0tLS1CRUdJTg=="}]
			tLogs: [{baseURL: "https://rekor.internal", hashAlgorithm: "sha-256", publicKey: "LS0tLS1CRUdJTg=="}]
			ctLogs: [{hashAlgorithm: "sha-384"}]
			timestampAuthorities?: _|_
		}
		remote?: _|_
	}
}

"refuses a repository over 512 KiB": test.#ComponentRender & _t & {
	parameter: source: repository: {root: _root, mirrorFS: strings.Repeat("A", 512*1024+1)}
	expect: error: =~"source.repository.mirrorFS is 512 KiB, more than the 512 KiB a TrustRoot takes here"
}

"refuses keys with none given": test.#ComponentRender & _t & {
	parameter: source: keys: {}
	expect: error: =~"source.keys gives no keys"
}

"refuses two sources at once": test.#ComponentRender & _t & {
	parameter: source: {mirror: {url: "https://tuf.internal", root: _root}, keys: {}}
	expect: error: =~"source"
}

"refuses an Application outside vela-system": test.#ComponentRender & _t & {
	context: {namespace: "payments", appNamespace: "payments"}
	parameter: source: mirror: {url: "https://tuf.internal", root: _root}
	expect: error: =~"trust-root writes a TrustRoot, which any image policy in the cluster may name"
}

"healthy once loaded, naming the mirror": test.#ComponentStatus & _t & {
	parameter: source: mirror: {url: "https://tuf.internal", root: _root}
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: {
		healthy: true
		message: "Trusts the TUF mirror https://tuf.internal"
		details: {source: "mirror", mirror: "https://tuf.internal"} @exact()
	}
}

"a copied repository and keys say so": test.#ComponentStatus & _t & {
	parameter: source: repository: {root: _root, mirrorFS: "H4sI"}
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: {message: "Trusts the TUF repository copied in", details: {source: "repository"} @exact()}
}

"keys": test.#ComponentStatus & _t & {
	parameter: source: keys: tLogs: [{baseURL: "https://rekor.internal", publicKey: "x"}]
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: message: "Trusts the keys given"
}

"unhealthy with the controller's reason": test.#ComponentStatus & _t & {
	parameter: source: mirror: {url: "https://tuf.internal", root: _root}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Failed"}]
	expect: {healthy: false, message: "Not loaded: Failed"}
}

"waiting until loaded": test.#ComponentStatus & _t & {
	parameter: source: mirror: {url: "https://tuf.internal", root: _root}
	observed: output: {}
	expect: {healthy: false, message: "Waiting for policy-controller to load it"}
}

"still loading while the controller's Ready condition is Unknown": test.#ComponentStatus & _t & {
	parameter: source: mirror: {url: "https://tuf.internal", root: _root}
	observed: output: status: conditions: [{type: "KeysInlined", status: "True"}, {type: "Ready", status: "Unknown"}]
	expect: {healthy: false, message: "Waiting for policy-controller to load it"}
}
