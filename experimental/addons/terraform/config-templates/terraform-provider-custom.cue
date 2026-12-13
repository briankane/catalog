import "encoding/yaml"

metadata: {
	name:        "terraform-provider-custom"
	alias:       "Terraform Provider: Custom"
	description: "Credentials for any Terraform provider as environment variables, for terraform-controller: a Provider in the Config's namespace, reading them from this Config's Secret. Baidu Cloud, UCloud, Elastic Cloud, vSphere, Huawei Cloud, Cloudflare and the rest go through this one"
	sensitive:   true
	scope:       "system"
}

template: {
	let Labels = {
		"config.oam.dev/catalog":  "velacore-config"
		"config.oam.dev/type":     "terraform-provider"
		"config.oam.dev/provider": "terraform-provider-custom"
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
		// terraform-controller passes each key to the Terraform Jobs as an environment variable.
		stringData: credentials: yaml.Marshal(parameter.env)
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
			provider: "custom"
			if parameter.region != _|_ {region: parameter.region}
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
		// +usage=Environment variables the Terraform provider reads its credentials from, by name, such as CLOUDFLARE_API_TOKEN, HW_ACCESS_KEY and HW_SECRET_KEY, or VSPHERE_USER and VSPHERE_PASSWORD
		// +ui:label=Environment
		env: [=~"^[A-Za-z_][A-Za-z0-9_]*$"]: string
		// +usage=Region the cloud resources go in, unless a Configuration names its own
		// +ui:label=Region
		region?: string
	}
}
