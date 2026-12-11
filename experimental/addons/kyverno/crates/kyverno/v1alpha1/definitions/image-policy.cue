import "strings"


"image-policy": {
	type:        "component"
	alias:       "Kyverno Image Policy"
	description: "A Kyverno ImageValidatingPolicy: Pods may run images matching the patterns only when they are signed, keyless by a known identity or with a known key, and pinned to the digest that was checked."
	attributes: {
		// An ImageValidatingPolicy or a NamespacedImageValidatingPolicy, by scope.
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				isHealth: *context.output.status.conditionStatus.ready | false
				"""#
			customStatus: #"""
				import "strings"

				_s: *context.output.status.conditionStatus | {}
				_false: [for c in *_s.conditions | [] if c.status != "True" {"\(c.type): \(*c.message | c.reason)"}]
				_verb: {Audit: "audits", Deny: "denies"}
				_spec: *context.output.spec | {}
				_images: [for m in *_spec.matchImageReferences | [] if m.glob != _|_ {m.glob}]
				_action: (*_spec.validationActions | ["Audit"])[0]
				message: [
					if len(_false) > 0 {_false[0]},
					if *_s.ready | false {"Ready: \(_verb[_action]) Pods with unsigned images matching \(strings.Join(_images, ", "))"},
					"Waiting for Kyverno to take the policy",
				][0]
				"""#
			details: #"""
				$cosign: (*context.output.spec.attestors | [{cosign: {}}])[0].cosign
				scope: [if context.output.kind == "ImageValidatingPolicy" {"cluster"}, "namespace"][0]
				action: (*context.output.spec.validationActions | ["Audit"])[0]
				verify: [if $cosign.keyless != _|_ {"keyless"}, "key"][0]
				"""#
		}
	}
}

template: {
	_verify: [for k in ["keyless", "key"] if parameter.verify[k] != _|_ {k}]

	errs: [
		if len(_verify) != 1 {"verify is exactly one of keyless or key"},
		if parameter.verify.key != _|_ if len([for k in ["publicKey", "kms"] if parameter.verify.key[k] != _|_ {k}]) != 1 {
			"key is exactly one of publicKey or kms"
		},
		if parameter.verify.keyless != _|_ if len([for k in ["subject", "subjectRegExp"] if parameter.verify.keyless[k] != _|_ {k}]) != 1 {
			"keyless is exactly one of subject or subjectRegExp"
		},
	]

	output: {
		apiVersion: "policies.kyverno.io/v1"
		kind: [if parameter.scope == "cluster" {"ImageValidatingPolicy"}, "NamespacedImageValidatingPolicy"][0]
		metadata: {
			name: context.name
			if parameter.scope == "namespace" {namespace: context.namespace}
		}
		spec: {
			validationActions: [parameter.action]
			failurePolicy: parameter.failurePolicy
			// Pods, and through Kyverno's autogen the controllers that make them.
			matchConstraints: resourceRules: [{apiGroups: [""], apiVersions: ["v1"], resources: ["pods"], operations: ["CREATE", "UPDATE"]}]
			matchImageReferences: [for g in parameter.images {glob: g}]
			attestors: [{
				name: "signer"
				cosign: {
					if parameter.verify.keyless != _|_ {
						keyless: identities: [{
							issuer: parameter.verify.keyless.issuer
							if parameter.verify.keyless.subject != _|_ {subject: parameter.verify.keyless.subject}
							if parameter.verify.keyless.subjectRegExp != _|_ {subjectRegExp: parameter.verify.keyless.subjectRegExp}
						}]
					}
					if parameter.verify.key != _|_ {
						key: {
							if parameter.verify.key.publicKey != _|_ {data: parameter.verify.key.publicKey}
							if parameter.verify.key.kms != _|_ {kms: parameter.verify.key.kms}
						}
					}
					if parameter.rekorURL != _|_ {ctlog: url: parameter.rekorURL}
				}
			}]
			validationConfigurations: {
				mutateDigest: parameter.mutateDigest
				verifyDigest: parameter.verifyDigest
				required:     parameter.required
			}
			if parameter.registrySecrets != _|_ {credentials: secrets: parameter.registrySecrets}
			validations: [{
				expression: "images.containers.map(image, verifyImageSignatures(image, [attestors.signer])).all(e, e > 0)"
				message:    "images matching \(strings.Join(parameter.images, ", ")) must be signed"
			}]
		}
	}

	parameter: {
		// +usage=namespace makes a NamespacedImageValidatingPolicy covering the Application's namespace alone; cluster makes an ImageValidatingPolicy covering every namespace Kyverno checks
		// +ui:label=Scope
		scope: *"namespace" | "cluster"
		// +usage=Images the policy checks, as glob patterns such as ghcr.io/acme/*. Other images are left alone
		// +ui:label=Images
		// +ui:placeholder=ghcr.io/acme/*
		images: [string, ...string]
		// +usage=Who must have signed the images
		// +ui:label=Verify
		// +ui:oneOf
		verify: {
			// +usage=Signed keyless with cosign, by an identity a Sigstore certificate names: an OIDC issuer and a subject, such as a GitHub Actions workflow
			// +ui:label=Keyless
			keyless?: {
				// +usage=OIDC issuer of the signer's identity, such as https://token.actions.githubusercontent.com
				// +ui:label=Issuer
				// +ui:placeholder=https://token.actions.githubusercontent.com
				issuer: string
				// +usage=The signer's identity exactly, such as a workflow's URL at a ref
				// +ui:label=Subject
				// +ui:placeholder=https://github.com/acme/shop/.github/workflows/release.yaml@refs/heads/main
				subject?: string
				// +usage=A regular expression the signer's identity must match, in place of subject
				// +ui:label=Subject Pattern
				subjectRegExp?: string
			}
			// +usage=Signed with cosign by a key pair: give its public key, or a KMS key Kyverno can read
			// +ui:label=Key
			key?: {
				// +usage=The public key, PEM encoded
				// +ui:label=Public Key
				// +ui:type=TextArea
				publicKey?: string
				// +usage=A KMS key URI, such as awskms:///arn:aws:kms:..., gcpkms://..., azurekms://... or hashivault://...
				// +ui:label=KMS
				kms?: =~"^[a-z]+://"
			}
		}
		// +usage=Audit records a Pod with an unsigned image in the policy reports and lets it run; Deny refuses it
		// +ui:label=Action
		action: *"Audit" | "Deny"
		// +usage=Rewrite each checked image to the digest that was verified, so a tag moved later can't swap it
		// +ui:label=Pin Digest
		// +ui:advanced
		mutateDigest: *true | bool
		// +usage=Refuse an image given by tag alone, once it has been checked
		// +ui:label=Verify Digest
		// +ui:advanced
		verifyDigest: *true | bool
		// +usage=Refuse an image matching the patterns that has no signature to check
		// +ui:label=Required
		// +ui:advanced
		required: *true | bool
		// +usage=What happens to a Pod when Kyverno can't check it, such as while it can't reach the registry: Fail refuses it, Ignore lets it run
		// +ui:label=Failure Policy
		// +ui:advanced
		failurePolicy: *"Fail" | "Ignore"
		// +usage=Rekor transparency log to check keyless signatures against. Default: the public Rekor
		// +ui:label=Rekor URL
		// +ui:advanced
		// +ui:placeholder=https://rekor.sigstore.dev
		rekorURL?: =~"^https?://"
		// +usage=Secrets in Kyverno's namespace, of type kubernetes.io/dockerconfigjson, to sign in to private registries with. A Pod's own pull secrets aren't used
		// +ui:label=Registry Secrets
		// +ui:advanced
		registrySecrets?: [...string]
	}
}
