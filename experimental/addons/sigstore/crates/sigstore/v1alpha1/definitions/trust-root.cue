import (
	"encoding/base64"
	"strings"
)

"trust-root": {
	type:        "component"
	alias:       "Trust Root"
	description: "Sigstore trust material an image policy can name in place of Sigstore's public instance: a TUF mirror the controller keeps current, a TUF repository copied in for an air-gapped cluster, or the keys of a private Fulcio, Rekor, CT log and timestamp authority. All of it is public. A TrustRoot is cluster-wide, so this is for platform Applications in vela-system."
	attributes: {
		workload: {
			definition: {
				apiVersion: "policy.sigstore.dev/v1alpha1"
				kind:       "TrustRoot"
			}
			type: "trustroots.policy.sigstore.dev"
		}
		status: {
			healthPolicy: #"""
				$ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				$ok: [for c in $ready {c.status == "True"}, false][0]
				isHealth: $ok == true
				"""#
			customStatus: #"""
				$ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				$st: [for c in $ready {*c.status | "Unknown"}, "Unknown"][0]
				$s: parameter.source
				message: [
					if $st == "Unknown" {"Waiting for policy-controller to load it"},
					if $st == "False" {"Not loaded: \([if $ready[0].message != _|_ {$ready[0].message}, if $ready[0].reason != _|_ {$ready[0].reason}, "no reason given"][0])"},
					if $s.mirror != _|_ {"Trusts the TUF mirror \($s.mirror.url)"},
					if $s.repository != _|_ {"Trusts the TUF repository copied in"},
					"Trusts the keys given",
				][0]
				"""#
			details: #"""
				source: [for k, _ in parameter.source {k}][0]
				if parameter.source.mirror != _|_ {mirror: parameter.source.mirror.url}
				"""#
		}
	}
}

template: {
	let S = parameter.source

	// A TUF root is base64 JSON in the TrustRoot; the JSON itself is taken as given.
	#Root: {
		in: string
		out: [if strings.HasPrefix(strings.TrimSpace(in), "{") {base64.Encode(null, strings.TrimSpace(in))}, strings.TrimSpace(in)][0]
	}

	output: {
		apiVersion: "policy.sigstore.dev/v1alpha1"
		kind:       "TrustRoot"
		metadata: name: context.name
		spec: {
			if S.mirror != _|_ {
				remote: {
					mirror: S.mirror.url
					root: (#Root & {in: S.mirror.root}).out
				}
			}
			if S.repository != _|_ {
				repository: {
					root: (#Root & {in: S.repository.root}).out
					mirrorFS: S.repository.mirrorFS
					if S.repository.targets != _|_ {targets: S.repository.targets}
				}
			}
			if S.keys != _|_ {
				sigstoreKeys: {
					for k in ["certificateAuthorities", "ctLogs", "tLogs", "timestampAuthorities"] if S.keys[k] != _|_ {(k): S.keys[k]}
				}
			}
		}
	}

	errs: [
		if context.appNamespace != "vela-system" {
			"trust-root writes a TrustRoot, which any image policy in the cluster may name: only Applications in vela-system may use it"
		},
		// etcd caps an object at about 1.5 MiB, and KubeVela records it again in the ResourceTracker.
		if S.repository != _|_ if len(S.repository.mirrorFS) > 512*1024 {
			"source.repository.mirrorFS is \(div(len(S.repository.mirrorFS), 1024)) KiB, more than the 512 KiB a TrustRoot takes here: serve the repository from a mirror inside the cluster and use source.mirror"
		},
		if S.keys != _|_ if len([for k, v in S.keys {k}]) == 0 {
			"source.keys gives no keys: list a certificate authority and a transparency log at least"
		},
	]

	#Subject: {
		// +usage=The organization in the authority's certificate
		// +ui:label=Organization
		organization: string
		// +usage=Its common name
		// +ui:label=Common Name
		commonName: string
	}
	#Authority: {
		// +usage=The authority's subject
		// +ui:label=Subject
		subject: #Subject
		// +usage=Its URL, such as https://fulcio.example.com
		// +ui:label=URL
		uri: =~"^https?://[^\\s]+$"
		// +usage=Its certificate chain, base64 of the PEM
		// +ui:label=Certificate Chain
		// +ui:type=TextArea
		certChain: string
	}
	#Log: {
		// +usage=The log's URL, such as https://rekor.example.com
		// +ui:label=Base URL
		baseURL: =~"^https?://[^\\s]+$"
		// +usage=The hash its entries use. Default: sha-256
		// +ui:label=Hash Algorithm
		hashAlgorithm: *"sha-256" | "sha-384" | "sha-512"
		// +usage=Its public key, base64 of the PEM
		// +ui:label=Public Key
		// +ui:type=TextArea
		publicKey: string
	}

	parameter: {
		// +usage=Where the trust material comes from
		// +ui:label=Source
		// +ui:oneOf
		source: close({
			// +usage=A TUF repository the controller reads and keeps current, such as a mirror of Sigstore's public one inside your network
			// +ui:label=TUF Mirror
			mirror: {
				// +usage=The mirror's URL
				// +ui:label=URL
				// +ui:placeholder=https://tuf.example.com
				url: =~"^https?://[^\\s]+$"
				// +usage=The repository's initial root.json, which every later root must chain to: the JSON, or base64 of it
				// +ui:label=Root
				// +ui:type=TextArea
				root: string
			}
		}) | close({
			// +usage=A TUF repository copied into the TrustRoot, for a cluster with no route to any mirror. Nothing refreshes it: replace it before its metadata expires
			// +ui:label=TUF Repository
			repository: {
				// +usage=The repository's root.json: the JSON, or base64 of it
				// +ui:label=Root
				// +ui:type=TextArea
				root: string
				// +usage=The repository as a gzipped tarball, base64 encoded, 512 KiB at most
				// +ui:label=Repository Tarball
				// +ui:type=TextArea
				mirrorFS: string
				// +usage=The targets directory inside it. Default: targets
				// +ui:label=Targets
				// +ui:advanced
				targets?: string
			}
		}) | close({
			// +usage=The keys of a private Sigstore, given directly, without TUF
			// +ui:label=Keys
			keys: {
				// +usage=Certificate authorities that issue signing certificates, such as a Fulcio
				// +ui:label=Certificate Authorities
				certificateAuthorities?: [...#Authority]
				// +usage=Certificate transparency logs
				// +ui:label=CT Logs
				ctLogs?: [...#Log]
				// +usage=Transparency logs of signatures, such as a Rekor
				// +ui:label=Transparency Logs
				tLogs?: [...#Log]
				// +usage=Timestamp authorities
				// +ui:label=Timestamp Authorities
				timestampAuthorities?: [...#Authority]
			}
		})
	}
}
