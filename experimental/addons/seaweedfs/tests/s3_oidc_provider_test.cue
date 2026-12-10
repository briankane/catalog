import "vela/test"

_provider: {
	definition: "seaweedfs/v1alpha1/s3-oidc-provider"
	context: {name: "spire", namespace: "shop"}
}

"trusts the issuer for the client IDs given": test.#ComponentRender & _provider & {
	parameter: {
		cluster: name: "files"
		issuerURL: "https://oidc.example.org"
		clientIDs: ["seaweedfs-s3"]
	}
	expect: output: {
		apiVersion: "seaweed.seaweedfs.com/v1"
		kind:       "S3OIDCProvider"
		metadata: {name: "spire", namespace: "shop"}
		spec: {
			seaweedRef: {name: "files"} @exact()
			issuerURL: "https://oidc.example.org"
			clientIDs: ["seaweedfs-s3"] @exact()
			reclaimPolicy: "Delete"
			thumbprints?:  _|_
		}
	}
}

"takes thumbprints, on a store in another namespace": test.#ComponentRender & _provider & {
	parameter: {
		cluster: {name: "files", namespace: "storage"}
		issuerURL: "https://oidc.example.org"
		clientIDs: ["seaweedfs-s3", "reports"]
		thumbprints: ["9E99A48A9960B14926BB7F3B02E22DA2B0AB7280"]
		reclaimPolicy: "Retain"
	}
	expect: output: spec: {
		seaweedRef: {name: "files", namespace: "storage"}
		clientIDs: ["seaweedfs-s3", "reports"] @exact()
		thumbprints: ["9E99A48A9960B14926BB7F3B02E22DA2B0AB7280"] @exact()
		reclaimPolicy: "Retain"
	}
}

"refuses an issuer that isn't https": test.#ComponentRender & _provider & {
	parameter: {cluster: name: "files", issuerURL: "http://oidc.example.org", clientIDs: ["a"]}
	expect: error: =~"http://oidc.example.org"
}

"refuses an issuer with no client IDs": test.#ComponentRender & _provider & {
	parameter: {cluster: name: "files", issuerURL: "https://oidc.example.org", clientIDs: []}
	expect: error: =~"clientIDs"
}

"refuses a thumbprint that isn't 40 hex characters": test.#ComponentRender & _provider & {
	parameter: {cluster: name: "files", issuerURL: "https://oidc.example.org", clientIDs: ["a"], thumbprints: ["abc"]}
	expect: error: =~"abc"
}

"healthy once Ready, naming the issuer and its ARN": test.#ComponentStatus & _provider & {
	parameter: {cluster: name: "files", issuerURL: "https://oidc.example.org", clientIDs: ["a"]}
	observed: output: status: {
		providerArn: "arn:aws:iam::seaweedfs:oidc-provider/oidc.example.org"
		conditions: [{type: "Ready", status: "True", reason: "Reconciled"}]
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {issuer: "https://oidc.example.org", arn: "arn:aws:iam::seaweedfs:oidc-provider/oidc.example.org"}
	}
}

"says why it isn't Ready": test.#ComponentStatus & _provider & {
	parameter: {cluster: name: "files", issuerURL: "https://oidc.example.org", clientIDs: ["a"]}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "ClusterRefForbidden", message: "no grant in storage lets shop reference files"}]
	expect: {healthy: false, message: "no grant in storage lets shop reference files"}
}

"waits for the operator before it reports anything": test.#ComponentStatus & _provider & {
	parameter: {cluster: name: "files", issuerURL: "https://oidc.example.org", clientIDs: ["a"]}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for the SeaweedFS operator"}
}
