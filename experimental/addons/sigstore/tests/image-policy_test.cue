import "vela/test"

_p: {
	definition: "sigstore/v1alpha1/image-policy"
	context: {name: "kubevela-images", appName: "image-policies", namespace: *"vela-system" | string, appNamespace: *"vela-system" | string}
}

_keyless: {
	images: ["docker.io/oamdev/vela-core**"]
	verify: keyless: {
		issuer:        "https://token.actions.githubusercontent.com"
		subjectRegExp: "^https://github.com/kubevela/kubevela/\\.github/workflows/registry\\.yml@refs/tags/v.*$"
	}
}

_pub: "-----BEGIN PUBLIC KEY-----\nMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEexample\n-----END PUBLIC KEY-----\n"

"keyless: a Fulcio certificate issued to the identity, logged in Rekor": test.#ComponentRender & _p & {
	parameter: _keyless
	expect: output: {
		apiVersion: "policy.sigstore.dev/v1beta1"
		kind:       "ClusterImagePolicy"
		metadata: name: "kubevela-images"
		spec: {
			images: [{glob: "index.docker.io/oamdev/vela-core**"}] @exact()
			mode:   "enforce"
			match?: _|_
			authorities: [{
				name: "authority"
				keyless: {
					identities: [{issuer: "https://token.actions.githubusercontent.com", subjectRegExp: "^https://github.com/kubevela/kubevela/\\.github/workflows/registry\\.yml@refs/tags/v.*$"}] @exact()
				} @exact()
				signatureFormat: "legacy"
			}] @exact()
		} @exact()
	}
}

"keyless against a private Fulcio and a trust root, by pattern": test.#ComponentRender & _p & {
	parameter: {
		images: ["registry.internal/**"]
		verify: keyless: {issuerRegExp: "^https://dex\\.internal$", subject: "ci@internal", fulcioURL: "https://fulcio.internal", trustRoot: "internal-sigstore"}
		format: "bundle"
	}
	expect: output: spec: authorities: [{
		keyless: {
			url: "https://fulcio.internal"
			identities: [{issuerRegExp: "^https://dex\\.internal$", subject: "ci@internal"}]
			trustRootRef: "internal-sigstore"
		} @exact()
		ctlog: {trustRootRef: "internal-sigstore"} @exact()
		signatureFormat: "bundle"
	}]
}

"a public key inline": test.#ComponentRender & _p & {
	parameter: {images: ["ghcr.io/acme/**"], verify: key: publicKey: _pub}
	expect: output: spec: authorities: [{
		key: {data: _pub, hashAlgorithm: "sha256"} @exact()
		keyless?: _|_
	}]
}

"a public key from a Secret in cosign-system": test.#ComponentRender & _p & {
	parameter: {images: ["ghcr.io/acme/**"], verify: key: {secretRef: "acme-cosign-pub", hashAlgorithm: "sha512"}}
	expect: output: spec: authorities: [{key: {secretRef: {name: "acme-cosign-pub"} @exact(), hashAlgorithm: "sha512"} @exact()}]
}

"a key in a KMS": test.#ComponentRender & _p & {
	parameter: {images: ["ghcr.io/acme/**"], verify: key: kms: "awskms:///arn:aws:kms:us-east-1:111122223333:alias/cosign"}
	expect: output: spec: authorities: [{key: {kms: "awskms:///arn:aws:kms:us-east-1:111122223333:alias/cosign", hashAlgorithm: "sha256"} @exact()}]
}

"allow admits matching images unchecked": test.#ComponentRender & _p & {
	parameter: {images: ["registry.k8s.io/pause*"], verify: allow: {}}
	expect: output: spec: authorities: [{name: "authority", static: {action: "pass"} @exact()}]
}

"deny refuses them, with a message": test.#ComponentRender & _p & {
	parameter: {images: ["docker.io/library/**"], verify: deny: message: "pull from the mirror"}
	expect: output: spec: authorities: [{static: {action: "fail", message: "pull from the mirror"} @exact(), signatureFormat?: _|_}]
}

"attestations, checked by CUE and Rego": test.#ComponentRender & _p & {
	parameter: _keyless & {
		attestations: [
			{name: "sbom", predicateType: "https://spdx.dev/Document", cue: "predicate: spdxVersion: \"SPDX-2.3\""},
			{name: "provenance", predicateType: "slsaprovenance", rego: "package sigstore\nisCompliant := true"},
			{name: "vuln", predicateType: "vuln"},
		]
	}
	expect: output: spec: authorities: [{attestations: [
		{name: "sbom", predicateType: "https://spdx.dev/Document", policy: {type: "cue", data: "predicate: spdxVersion: \"SPDX-2.3\""}},
		{name: "provenance", predicateType: "slsaprovenance", policy: {type: "rego", data: "package sigstore\nisCompliant := true"}},
		{name: "vuln", predicateType: "vuln", policy?: _|_},
	] @exact()
	}]
}

"opted-in matches only workloads labelled for it, of every podspec kind": test.#ComponentRender & _p & {
	parameter: _keyless & {appliesTo: "opted-in", mode: "warn"}
	_sel: {matchLabels: {"sigstore.oam.dev/policy": "kubevela-images"} @exact()}
	expect: output: spec: {
		mode: "warn"
		match: [
			{group: "", version: "v1", resource: "pods", selector: _sel},
			{group: "apps", version: "v1", resource: "deployments", selector: _sel},
			{group: "apps", version: "v1", resource: "replicasets", selector: _sel},
			{group: "apps", version: "v1", resource: "statefulsets", selector: _sel},
			{group: "apps", version: "v1", resource: "daemonsets", selector: _sel},
			{group: "batch", version: "v1", resource: "jobs", selector: _sel},
			{group: "batch", version: "v1", resource: "cronjobs", selector: _sel},
		] @exact()
	}
}

// --- refusals ---

"refuses an Application outside vela-system": test.#ComponentRender & _p & {
	context: {namespace: "payments", appNamespace: "payments"}
	parameter: _keyless
	expect: error: =~"image-policy writes a ClusterImagePolicy, which every namespace in policy-controller's scope is checked against"
}

"refuses keyless with no issuer": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: keyless: subject: "x"}
	expect: error: =~"verify.keyless needs issuer or issuerRegExp, one of them"
}

"refuses keyless with both issuer forms": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: keyless: {issuer: "https://a", issuerRegExp: "a", subject: "x"}}
	expect: error: =~"verify.keyless needs issuer or issuerRegExp, one of them"
}

"refuses keyless with both subject forms": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: keyless: {issuer: "https://a", subject: "x", subjectRegExp: "x"}}
	expect: error: =~"verify.keyless needs subject or subjectRegExp, one of them"
}

"refuses keyless with no subject": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: keyless: issuer: "https://a"}
	expect: error: =~"verify.keyless needs subject or subjectRegExp, one of them"
}

"refuses a key given two ways": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: key: {publicKey: _pub, secretRef: "k"}}
	expect: error: =~"verify.key needs one of publicKey, secretRef or kms"
}

"refuses a key given no way": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: key: {}}
	expect: error: =~"verify.key needs one of publicKey, secretRef or kms"
}

"refuses a private key without repeating it": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: key: publicKey: "-----BEGIN ENCRYPTED SIGSTORE PRIVATE KEY-----\nc2VjcmV0LWJ5dGVz\n-----END ENCRYPTED SIGSTORE PRIVATE KEY-----"}
	expect: error: =~"verify.key.publicKey holds a private key, which must never reach the cluster" & !~"c2VjcmV0LWJ5dGVz"
}

"refuses a public key that isn't PEM": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: key: publicKey: "MFkwEwYHKoZIzj0CAQ"}
	expect: error: =~"verify.key.publicKey is not a PEM public key"
}

"refuses attestations without a signer": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: allow: {}, attestations: [{name: "sbom", predicateType: "spdxjson"}]}
	expect: error: =~"attestations need a signer to trust"
}

"refuses an attestation with two policies": test.#ComponentRender & _p & {
	parameter: _keyless & {attestations: [{name: "sbom", predicateType: "spdxjson", cue: "a", rego: "b"}]}
	expect: error: =~"attestations sbom has both cue and rego"
}

"refuses two kinds of verification at once": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: {allow: {}, deny: {}}}
	expect: error: =~"verify"
}

"refuses an image policy with no images": test.#ComponentRender & _p & {
	parameter: {images: [], verify: allow: {}}
	expect: error: =~"images"
}

"refuses a KMS URI of an unknown scheme": test.#ComponentRender & _p & {
	parameter: {images: ["a/**"], verify: key: kms: "file:///tmp/cosign.key"}
	expect: error: =~"kms"
}

// --- status ---

"healthy once policy-controller accepts it, saying what it enforces": test.#ComponentStatus & _p & {
	parameter: _keyless
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: {
		healthy: true
		message: "Enforces keyless signatures by https://token.actions.githubusercontent.com, ^https://github.com/kubevela/kubevela/\\.github/workflows/registry\\.yml@refs/tags/v.*$ on docker.io/oamdev/vela-core**"
		details: {mode: "enforce", verify: "keyless", images: "docker.io/oamdev/vela-core**", appliesTo: "all"} @exact()
	}
}

"warn mode says so": test.#ComponentStatus & _p & {
	parameter: {images: ["ghcr.io/acme/**"], verify: key: secretRef: "acme-cosign-pub", mode: "warn"}
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: message: "Warns on images without signatures by the public key in Secret acme-cosign-pub on ghcr.io/acme/**"
}

"an inline key, a KMS key, allow and deny each say so": test.#ComponentStatus & _p & {
	parameter: {images: ["a/**", "b/**"], verify: key: publicKey: _pub}
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: message: "Enforces signatures by its public key on a/**, b/**"
}

"a KMS key": test.#ComponentStatus & _p & {
	parameter: {images: ["a/**"], verify: key: kms: "gcpkms://projects/p/locations/l/keyRings/r/cryptoKeys/k"}
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: message: "Enforces signatures by the key at gcpkms://projects/p/locations/l/keyRings/r/cryptoKeys/k on a/**"
}

"allow": test.#ComponentStatus & _p & {
	parameter: {images: ["registry.k8s.io/pause*"], verify: allow: {}}
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: {message: "Admits registry.k8s.io/pause* unchecked", details: verify: "allow"}
}

"deny": test.#ComponentStatus & _p & {
	parameter: {images: ["docker.io/library/**"], verify: deny: {}}
	observed: output: status: conditions: [{type: "Ready", status: "True"}]
	expect: message: "Refuses docker.io/library/**"
}

"unhealthy with the controller's reason when it isn't accepted": test.#ComponentStatus & _p & {
	parameter: _keyless
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "Failed", message: "trustroot internal-sigstore not found"}]
	expect: {healthy: false, message: "Not accepted: trustroot internal-sigstore not found"}
}

"waiting until reconciled": test.#ComponentStatus & _p & {
	parameter: _keyless
	observed: output: {}
	expect: {healthy: false, message: "Waiting for policy-controller to accept it"}
}

// policy-controller matches globs against the reference as it normalises it, so Docker Hub is index.docker.io.
"Docker Hub globs are written as policy-controller matches them": test.#ComponentRender & _p & {
	parameter: {
		images: ["docker.io/oamdev/vela-core**", "oamdev/vela-cli**", "nginx*", "index.docker.io/library/redis*", "ghcr.io/acme/**", "localhost:5000/app*", "localhost/tools/**", "registry.internal/team/**"]
		verify: allow: {}
	}
	expect: output: spec: {
		images: [
			{glob: "index.docker.io/oamdev/vela-core**"},
			{glob: "index.docker.io/oamdev/vela-cli**"},
			{glob: "index.docker.io/library/nginx*"},
			{glob: "index.docker.io/library/redis*"},
			{glob: "ghcr.io/acme/**"},
			{glob: "localhost:5000/app*"},
			{glob: "localhost/tools/**"},
			{glob: "registry.internal/team/**"},
		] @exact()
	}
}

"still waiting while the controller's Ready condition is Unknown": test.#ComponentStatus & _p & {
	parameter: _keyless
	observed: output: status: conditions: [{type: "Ready", status: "Unknown"}]
	expect: {healthy: false, message: "Waiting for policy-controller to accept it"}
}
