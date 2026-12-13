import "encoding/yaml"

metadata: {
	name:        "terraform-provider-aws"
	alias:       "Terraform Provider: AWS"
	description: "AWS credentials for terraform-controller: a Provider in the Config's namespace, reading an access key kept in this Config's Secret"
	sensitive:   true
	scope:       "system"
}

template: {
	// The credentials as terraform-controller reads them for aws.
	let Credentials = {
		awsAccessKeyID:     parameter.accessKeyID
		awsSecretAccessKey: parameter.secretAccessKey
		if parameter.sessionToken != _|_ {awsSessionToken: parameter.sessionToken}
	}
	let Labels = {
		"config.oam.dev/catalog":  "velacore-config"
		"config.oam.dev/type":     "terraform-provider"
		"config.oam.dev/provider": "terraform-provider-aws"
	}

	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
			labels:    Labels
		}
		type: "Opaque"
		stringData: credentials: yaml.Marshal(Credentials)
	}

	outputs: provider: {
		apiVersion: "terraform.core.oam.dev/v1beta1"
		kind:       "Provider"
		metadata: {
			name: parameter.name
			// KubeVela's Config controller puts every output in the Config's namespace.
			namespace: context.namespace
			labels:    Labels
		}
		spec: {
			provider: "aws"
			region:   parameter.region
			credentials: {
				source: "Secret"
				secretRef: {name: context.name, namespace: context.namespace, key: "credentials"}
			}
		}
	}

	parameter: {
		// +usage=Name of the Provider, in the Config's namespace, that Configurations name. A Configuration naming none uses default in namespace default
		// +ui:label=Provider Name
		name: *"default" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The access key's ID
		// +ui:label=Access Key ID
		accessKeyID: string
		// +usage=The access key's secret
		// +ui:label=Secret Access Key
		// +ui:type=Password
		secretAccessKey: string
		// +usage=A session token, for temporary credentials
		// +ui:label=Session Token
		// +ui:type=Password
		sessionToken?: string
		// +usage=Region the cloud resources go in, unless a Configuration names its own
		// +ui:label=Region
		// +ui:placeholder=eu-west-1
		region: string
	}
}
