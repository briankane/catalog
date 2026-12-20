import "strings"

"image-policy": {
	type:        "component"
	alias:       "Image Policy"
	description: "An image policy policy-controller enforces at admission: pods whose images match its globs start only with a signature the policy trusts, keyless from an OIDC identity or by public key, and the attestations it asks for. A ClusterImagePolicy applies to every namespace in scope, so this is for platform Applications in vela-system."
	attributes: {
		workload: {
			definition: {
				apiVersion: "policy.sigstore.dev/v1beta1"
				kind:       "ClusterImagePolicy"
			}
			type: "clusterimagepolicies.policy.sigstore.dev"
		}
		status: {
			healthPolicy: #"""
				$ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				$ok: [for c in $ready {c.status == "True"}, false][0]
				isHealth: $ok == true
				"""#
			customStatus: #"""
				import "strings"

				$ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				$st: [for c in $ready {*c.status | "Unknown"}, "Unknown"][0]
				$v: parameter.verify
				$globs: strings.Join(parameter.images, ", ")
				$how: [
					if $v.keyless != _|_ {"keyless signatures by \(*$v.keyless.issuer | $v.keyless.issuerRegExp), \(*$v.keyless.subject | $v.keyless.subjectRegExp)"},
					if $v.key != _|_ if $v.key.secretRef != _|_ {"signatures by the public key in Secret \($v.key.secretRef)"},
					if $v.key != _|_ if $v.key.kms != _|_ {"signatures by the key at \($v.key.kms)"},
					if $v.key != _|_ {"signatures by its public key"},
					"",
				][0]
				$verb: [if (*parameter.mode | "enforce") == "warn" {"Warns on images without"}, "Enforces"][0]
				message: [
					if $st == "Unknown" {"Waiting for policy-controller to accept it"},
					if $st == "False" {"Not accepted: \([if $ready[0].message != _|_ {$ready[0].message}, if $ready[0].reason != _|_ {$ready[0].reason}, "no reason given"][0])"},
					if $v.allow != _|_ {"Admits \($globs) unchecked"},
					if $v.deny != _|_ {"Refuses \($globs)"},
					"\($verb) \($how) on \($globs)",
				][0]
				"""#
			details: #"""
				import "strings"

				mode: *parameter.mode | "enforce"
				verify: [for k, _ in parameter.verify {k}][0]
				images: strings.Join(parameter.images, ", ")
				appliesTo: *parameter.appliesTo | "all"
				"""#
		}
	}
}

template: {
	let V = parameter.verify

	// The podspec kinds the webhook checks, each matched by the trait's label when the policy is opted into.
	let Kinds = [
		{group: "", version: "v1", resource: "pods"},
		{group: "apps", version: "v1", resource: "deployments"},
		{group: "apps", version: "v1", resource: "replicasets"},
		{group: "apps", version: "v1", resource: "statefulsets"},
		{group: "apps", version: "v1", resource: "daemonsets"},
		{group: "batch", version: "v1", resource: "jobs"},
		{group: "batch", version: "v1", resource: "cronjobs"},
	]
	let Static = V.allow != _|_ || V.deny != _|_

	output: {
		apiVersion: "policy.sigstore.dev/v1beta1"
		kind:       "ClusterImagePolicy"
		metadata: name: context.name
		spec: {
			images: [for g in parameter.images {glob: (#Hub & {in: g}).out}]
			mode: parameter.mode
			if parameter.appliesTo == "opted-in" {
				match: [for k in Kinds {k & {selector: matchLabels: "sigstore.oam.dev/policy": context.name}}]
			}
			authorities: [{
				name: "authority"
				if V.keyless != _|_ {
					keyless: {
						if V.keyless.fulcioURL != _|_ {url: V.keyless.fulcioURL}
						identities: [{
							if V.keyless.issuer != _|_ {issuer: V.keyless.issuer}
							if V.keyless.issuerRegExp != _|_ {issuerRegExp: V.keyless.issuerRegExp}
							if V.keyless.subject != _|_ {subject: V.keyless.subject}
							if V.keyless.subjectRegExp != _|_ {subjectRegExp: V.keyless.subjectRegExp}
						}]
						if V.keyless.trustRoot != _|_ {trustRootRef: V.keyless.trustRoot}
					}
					if V.keyless.trustRoot != _|_ {ctlog: trustRootRef: V.keyless.trustRoot}
				}
				if V.key != _|_ {
					key: {
						if V.key.publicKey != _|_ {data: V.key.publicKey}
						if V.key.secretRef != _|_ {secretRef: name: V.key.secretRef}
						if V.key.kms != _|_ {kms: V.key.kms}
						hashAlgorithm: V.key.hashAlgorithm
					}
				}
				if V.allow != _|_ {static: action: "pass"}
				if V.deny != _|_ {
					static: {
						action: "fail"
						if V.deny.message != _|_ {message: V.deny.message}
					}
				}
				if !Static {signatureFormat: parameter.format}
				if parameter.attestations != _|_ {
					attestations: [for a in parameter.attestations {
						name:          a.name
						predicateType: a.predicateType
						if a.cue != _|_ {policy: {type: "cue", data: a.cue}}
						if a.rego != _|_ {policy: {type: "rego", data: a.rego}}
					}]
				}
			}]
		}
	}

	// policy-controller matches a glob against the reference as it normalises it, where Docker Hub is index.docker.io
	// and an official image is under library/, so a glob is written that way too.
	#Hub: {
		in: string
		let First = strings.Split(in, "/")[0]
		let Hub = !strings.Contains(in, "/") || !(strings.Contains(First, ".") || strings.Contains(First, ":") || First == "localhost")
		let Path = [
			if strings.HasPrefix(in, "docker.io/") {strings.TrimPrefix(in, "docker.io/")},
			if strings.HasPrefix(in, "index.docker.io/") {strings.TrimPrefix(in, "index.docker.io/")},
			if Hub {in},
			"",
		][0]
		out: [
			if Path != "" if !strings.Contains(Path, "/") {"index.docker.io/library/\(Path)"},
			if Path != "" {"index.docker.io/\(Path)"},
			in,
		][0]
	}

	let KeyCount = len([for f in ["publicKey", "secretRef", "kms"] if V.key != _|_ if V.key[f] != _|_ {f}])
	errs: [
		if context.appNamespace != "vela-system" {
			"image-policy writes a ClusterImagePolicy, which every namespace in policy-controller's scope is checked against: only Applications in vela-system may use it"
		},
		if V.keyless != _|_ if (V.keyless.issuer != _|_) == (V.keyless.issuerRegExp != _|_) {
			"verify.keyless needs issuer or issuerRegExp, one of them: the OIDC issuer that vouched for the signer, such as https://token.actions.githubusercontent.com"
		},
		if V.keyless != _|_ if (V.keyless.subject != _|_) == (V.keyless.subjectRegExp != _|_) {
			"verify.keyless needs subject or subjectRegExp, one of them: the signer's identity, such as a workflow URL or an email address"
		},
		if V.key != _|_ if KeyCount != 1 {
			"verify.key needs one of publicKey, secretRef or kms"
		},
		// Never the key itself in the message: it would land in the Application's status.
		if V.key != _|_ if V.key.publicKey != _|_ if strings.Contains(V.key.publicKey, "PRIVATE KEY") {
			"verify.key.publicKey holds a private key, which must never reach the cluster: give its public half (cosign public-key --key cosign.key)"
		},
		if V.key != _|_ if V.key.publicKey != _|_ if !strings.Contains(V.key.publicKey, "PRIVATE KEY") if !strings.HasPrefix(strings.TrimSpace(V.key.publicKey), "-----BEGIN PUBLIC KEY-----") {
			"verify.key.publicKey is not a PEM public key: it starts -----BEGIN PUBLIC KEY-----, as cosign.pub does"
		},
		if Static if parameter.attestations != _|_ {
			"attestations need a signer to trust: use verify.keyless or verify.key, not allow or deny"
		},
		if parameter.attestations != _|_ for a in parameter.attestations if a.cue != _|_ if a.rego != _|_ {
			"attestations \(a.name) has both cue and rego: give one policy"
		},
	]

	parameter: {
		// +usage=Image references this policy covers, as globs: ghcr.io/acme/** for every image under ghcr.io/acme, nginx* for a repository and its tags, Docker Hub's written as policy-controller matches them (index.docker.io/library/nginx*). A pod whose image matches no policy is admitted, warned or refused as the addon's noMatch says
		// +ui:label=Images
		// +ui:placeholder=ghcr.io/acme/**
		images: [string, ...=~"^[^\\s]+$"]
		// +usage=What a matching image must carry
		// +ui:label=Verify
		// +ui:oneOf
		verify: close({
			// +usage=A keyless signature: a short-lived certificate from Sigstore's Fulcio, issued to an OIDC identity and logged in Rekor
			// +ui:label=Keyless
			keyless: {
				// +usage=The OIDC issuer that vouched for the signer, such as https://token.actions.githubusercontent.com for GitHub Actions
				// +ui:label=Issuer
				// +ui:placeholder=https://token.actions.githubusercontent.com
				issuer?: =~"^https://[^\\s]+$"
				// +usage=The issuer as a regular expression, in place of issuer
				// +ui:label=Issuer Pattern
				// +ui:advanced
				issuerRegExp?: string
				// +usage=The signer's identity, as the certificate names it: a workflow URL such as https://github.com/acme/api/.github/workflows/release.yml@refs/heads/main, or an email address
				// +ui:label=Subject
				// +ui:placeholder=https://github.com/acme/api/.github/workflows/release.yml@refs/heads/main
				subject?: string
				// +usage=The signer's identity as a regular expression, in place of subject, such as ^https://github.com/acme/api/\.github/workflows/release\.yml@refs/tags/v.*$
				// +ui:label=Subject Pattern
				subjectRegExp?: string
				// +usage=A private Fulcio's URL. Default: Sigstore's public instance
				// +ui:label=Fulcio URL
				// +ui:advanced
				// +ui:placeholder=https://fulcio.sigstore.dev
				fulcioURL?: =~"^https://[^\\s]+$"
				// +usage=A trust-root component's name, to trust its Fulcio, Rekor and CT log keys in place of Sigstore's public ones, as an air-gapped or private Sigstore needs
				// +ui:label=Trust Root
				// +ui:advanced
				trustRoot?: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
			}
		}) | close({
			// +usage=A signature by a key pair, checked with its public key. Never give the private key
			// +ui:label=Public Key
			key: {
				// +usage=The public key in PEM, as cosign generate-key-pair writes cosign.pub. It is public: no secret goes into the Application
				// +ui:label=Public Key
				// +ui:type=TextArea
				publicKey?: string
				// +usage=A Secret in cosign-system holding the public key under the key cosign.pub, in place of publicKey, for a key someone else rotates
				// +ui:label=Secret
				// +ui:placeholder=acme-cosign-pub
				secretRef?: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
				// +usage=A key in a KMS, in place of publicKey, such as awskms:///arn:aws:kms:us-east-1:111122223333:alias/cosign: the webhook reads its public half with its own cloud identity
				// +ui:label=KMS Key
				// +ui:placeholder=awskms:///arn:aws:kms:us-east-1:111122223333:alias/cosign
				kms?: =~"^(awskms|gcpkms|azurekms|hashivault)://[^\\s]+$"
				// +usage=The digest the signature was made over. Default: sha256
				// +ui:label=Hash Algorithm
				// +ui:advanced
				hashAlgorithm: *"sha256" | "sha224" | "sha384" | "sha512"
			}
		}) | close({
			// +usage=Admit matching images without checking them, as an exception to a wider policy
			// +ui:label=Allow
			allow: {}
		}) | close({
			// +usage=Refuse every matching image
			// +ui:label=Deny
			deny: {
				// +usage=What the refusal says
				// +ui:label=Message
				message?: string
			}
		})
		// +usage=How the signatures are stored: legacy, cosign's .sig tags (cosign 2 and earlier); bundle, Sigstore bundles as OCI referrers, cosign 3's default. Default: legacy
		// +ui:label=Signature Format
		// +ui:optionLabel=legacy:Legacy .sig tags
		// +ui:optionLabel=bundle:Sigstore bundles
		format: *"legacy" | "bundle"
		// +usage=Attestations the image must also carry, signed by the same signer, each checked by an optional CUE or Rego policy over its predicate
		// +ui:label=Attestations
		// +ui:rowKey=name
		// +ui:itemLabel=name
		attestations?: [...{
			// +usage=A name for the attestation, unique in this policy
			// +ui:label=Name
			// +ui:placeholder=sbom
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Its predicate type: spdxjson, cyclonedx, slsaprovenance, vuln, custom, or a URL such as https://spdx.dev/Document
			// +ui:label=Predicate Type
			// +ui:placeholder=https://spdx.dev/Document
			predicateType: string
			// +usage=A CUE policy the predicate must satisfy
			// +ui:label=CUE Policy
			// +ui:type=TextArea
			cue?: string
			// +usage=A Rego policy the predicate must satisfy, in place of cue
			// +ui:label=Rego Policy
			// +ui:type=TextArea
			// +ui:advanced
			rego?: string
		}]
		// +usage=enforce refuses a pod whose image fails the policy; warn admits it with a warning, to try a policy before enforcing it. Default: enforce
		// +ui:label=Mode
		// +ui:optionLabel=enforce:Refuse failing pods
		// +ui:optionLabel=warn:Admit them with a warning
		mode: *"enforce" | "warn"
		// +usage=Which workloads it applies to: all, every pod whose image matches (the default); opted-in, only workloads an Application marks for it with the sigstore/v1alpha1/signed-images trait or the sigstore-require-signed-images policy
		// +ui:label=Applies To
		// +ui:optionLabel=all:Every matching image
		// +ui:optionLabel=opted-in:Workloads that opt in
		appliesTo: *"all" | "opted-in"
	}
}
