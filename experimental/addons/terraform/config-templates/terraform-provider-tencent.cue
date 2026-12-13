import "encoding/yaml"

metadata: {
	name:        "terraform-provider-tencent"
	alias:       "Terraform Provider: Tencent Cloud"
	description: "Tencent Cloud credentials for terraform-controller: a Provider in the Config's namespace, reading an API key kept in this Config's Secret"
	sensitive:   true
	scope:       "system"
}

template: {
	// The credentials as terraform-controller reads them for tencent.
	let Credentials = {
		secretID:  parameter.secretID
		secretKey: parameter.secretKey
	}
	let Labels = {
		"config.oam.dev/catalog":  "velacore-config"
		"config.oam.dev/type":     "terraform-provider"
		"config.oam.dev/provider": "terraform-provider-tencent"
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
			provider: "tencent"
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
		// +usage=The API key's SecretId
		// +ui:label=SecretId
		secretID: string
		// +usage=The API key's SecretKey
		// +ui:label=SecretKey
		// +ui:type=Password
		secretKey: string
		// +usage=Region the cloud resources go in, unless a Configuration names its own
		// +ui:label=Region
		// +ui:placeholder=ap-guangzhou
		region: string
	}
}
