import "encoding/yaml"

metadata: {
	name:        "terraform-provider-alibaba"
	alias:       "Terraform Provider: Alibaba Cloud"
	description: "Alibaba Cloud credentials for terraform-controller: a Provider in the Config's namespace, reading an AccessKey kept in this Config's Secret"
	sensitive:   true
	scope:       "system"
}

template: {
	// The credentials as terraform-controller reads them for alibaba.
	let Credentials = {
		accessKeyID:     parameter.accessKeyID
		accessKeySecret: parameter.accessKeySecret
		if parameter.securityToken != _|_ {securityToken: parameter.securityToken}
	}
	let Labels = {
		"config.oam.dev/catalog":  "velacore-config"
		"config.oam.dev/type":     "terraform-provider"
		"config.oam.dev/provider": "terraform-provider-alibaba"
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
			provider: "alibaba"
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
		// +usage=The AccessKey's ID
		// +ui:label=AccessKey ID
		accessKeyID: string
		// +usage=The AccessKey's secret
		// +ui:label=AccessKey Secret
		// +ui:type=Password
		accessKeySecret: string
		// +usage=An STS token, for temporary credentials
		// +ui:label=Security Token
		// +ui:type=Password
		securityToken?: string
		// +usage=Region the cloud resources go in, unless a Configuration names its own
		// +ui:label=Region
		// +ui:placeholder=cn-hongkong
		region: string
	}
}
