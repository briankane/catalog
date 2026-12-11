import "vela/test"

_ivpol: {
	definition: "../crates/kyverno/v1alpha1/definitions/image-policy"
	context: {name: "signed-images", namespace: "shop"}
}

_keyless: keyless: {issuer: "https://token.actions.githubusercontent.com", subject: "https://github.com/acme/shop/.github/workflows/release.yaml@refs/heads/main"}

_pem: """
	-----BEGIN PUBLIC KEY-----
	MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE8nXRh950IZbRj8Ra/N9sbqOPZrfM
	5/KAQN0/KjHcorm/J5yctVd7iEcnessRQjU917hmKO6JWVGHpDguIyakZA==
	-----END PUBLIC KEY-----
	"""

_check: "images.containers.map(image, verifyImageSignatures(image, [attestors.signer])).all(e, e > 0)"

"keyless: images from GitHub Actions, audited on Pods in the Application's namespace": test.#ComponentRender & _ivpol & {
	parameter: {
		images: ["ghcr.io/acme/*"]
		verify: _keyless
	}
	expect: output: {
		apiVersion: "policies.kyverno.io/v1"
		kind:       "NamespacedImageValidatingPolicy"
		metadata: {name: "signed-images", namespace: "shop"}
		spec: {
			validationActions: ["Audit"] @exact()
			failurePolicy: "Fail"
			matchConstraints: resourceRules: [{apiGroups: [""], apiVersions: ["v1"], resources: ["pods"], operations: ["CREATE", "UPDATE"]}] @exact()
			matchImageReferences: [{glob: "ghcr.io/acme/*"}] @exact()
			attestors: [{name: "signer", cosign: {keyless: identities: [{issuer: _keyless.keyless.issuer, subject: _keyless.keyless.subject}] @exact()} @exact()}] @exact()
			validationConfigurations: {mutateDigest: true, verifyDigest: true, required: true} @exact()
			validations: [{expression: _check, message: "images matching ghcr.io/acme/* must be signed"}] @exact()
			credentials?: _|_
		} @exact()
	}
}

"keyless with a subject pattern and a private Rekor": test.#ComponentRender & _ivpol & {
	parameter: {
		images: ["registry.example.com/*"]
		verify: keyless: {issuer: "https://dex.example.com", subjectRegExp: "^.*@example\\.com$"}
		rekorURL: "https://rekor.example.com"
	}
	expect: output: spec: attestors: [{cosign: {
		keyless: identities: [{issuer: "https://dex.example.com", subjectRegExp: "^.*@example\\.com$", subject?: _|_}] @exact()
		ctlog: url: "https://rekor.example.com"
	}}]
}

"a public key, cluster wide, enforced, with registry credentials by Secret name": test.#ComponentRender & _ivpol & {
	parameter: {
		scope: "cluster"
		images: ["registry.example.com/*", "ghcr.io/acme/*"]
		verify: key: publicKey: _pem
		action: "Deny"
		registrySecrets: ["registry-pull"]
		mutateDigest: false
	}
	expect: output: {
		kind: "ImageValidatingPolicy"
		spec: {
			validationActions: ["Deny"] @exact()
			matchImageReferences: [{glob: "registry.example.com/*"}, {glob: "ghcr.io/acme/*"}] @exact()
			attestors: [{name: "signer", cosign: {key: {data: _pem} @exact()} @exact()}] @exact()
			credentials: {secrets: ["registry-pull"]} @exact()
			validationConfigurations: mutateDigest: false
			validations: [{message: "images matching registry.example.com/*, ghcr.io/acme/* must be signed"}]
		}
	}
}

"a KMS key": test.#ComponentRender & _ivpol & {
	parameter: {images: ["*"], verify: key: kms: "awskms:///arn:aws:kms:eu-west-1:111122223333:key/abcd"}
	expect: output: spec: attestors: [{cosign: key: {kms: "awskms:///arn:aws:kms:eu-west-1:111122223333:key/abcd"} @exact()}]
}

"refuses both a key and keyless": test.#ComponentRender & _ivpol & {
	parameter: {images: ["*"], verify: {_keyless, key: publicKey: _pem}}
	expect: error: =~"verify is exactly one of keyless or key"
}

"refuses a key with neither a public key nor a KMS URI": test.#ComponentRender & _ivpol & {
	parameter: {images: ["*"], verify: key: {}}
	expect: error: =~"key is exactly one of publicKey or kms"
}

"refuses keyless with neither a subject nor a pattern": test.#ComponentRender & _ivpol & {
	parameter: {images: ["*"], verify: keyless: issuer: "https://token.actions.githubusercontent.com"}
	expect: error: =~"keyless is exactly one of subject or subjectRegExp"
}

"refuses a policy matching no images": test.#ComponentRender & _ivpol & {
	parameter: {images: [], verify: _keyless}
	expect: error: =~"images"
}

"refuses Warn, which an image policy doesn't take": test.#ComponentRender & _ivpol & {
	parameter: {images: ["*"], verify: _keyless, action: "Warn"}
	expect: error: =~"Warn"
}

"healthy once Kyverno has its webhook up": test.#ComponentStatus & _ivpol & {
	parameter: {images: ["ghcr.io/acme/*"], verify: _keyless, action: "Deny"}
	observed: output: status: conditionStatus: {
		ready: true
		conditions: [{type: "WebhookConfigured", status: "True", reason: "Succeeded", message: "Webhook configured.", lastTransitionTime: "2026-12-11T12:00:00Z"}]
	}
	expect: {
		healthy: true
		message: "Ready: denies Pods with unsigned images matching ghcr.io/acme/*"
		details: {scope: "namespace", action: "Deny", verify: "keyless"}
	}
}

"not healthy before Kyverno reports on it": test.#ComponentStatus & _ivpol & {
	parameter: {images: ["*"], verify: _keyless}
	observed: output: {}
	expect: {
		healthy: false
		message: "Waiting for Kyverno to take the policy"
	}
}
