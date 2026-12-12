import "encoding/yaml"

metadata: {
	name:        "terraform-provider-azure"
	alias:       "Terraform Provider: Azure"
	description: "Azure credentials for terraform-controller: a Provider in namespace default, reading a service principal kept in this Config's Secret"
	sensitive:   true
	scope:       "system"
}

template: {
	// The credentials as terraform-controller reads them for azure.
	let Credentials = {
		armClientID:       parameter.clientID
		armClientSecret:   parameter.clientSecret
		armSubscriptionID: parameter.subscriptionID
		armTenantID:       parameter.tenantID
	}
	let Labels = {
		"config.oam.dev/catalog":  "velacore-config"
		"config.oam.dev/type":     "terraform-provider"
		"config.oam.dev/provider": "terraform-provider-azure"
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
			// VelaUX lists Providers here, and a Configuration naming none uses default/default.
			namespace: "default"
			labels:    Labels
		}
		spec: {
			provider: "azure"
			credentials: {
				source: "Secret"
				secretRef: {name: context.name, namespace: context.namespace, key: "credentials"}
			}
		}
	}

	parameter: {
		// +usage=Name of the Provider, in namespace default, that Configurations name. A Configuration naming none uses default
		// +ui:label=Provider Name
		name: *"default" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The service principal's application (client) ID
		// +ui:label=Client ID
		clientID: string
		// +usage=The service principal's secret
		// +ui:label=Client Secret
		// +ui:type=Password
		clientSecret: string
		// +usage=The subscription the resources go in
		// +ui:label=Subscription ID
		subscriptionID: string
		// +usage=The directory (tenant) ID
		// +ui:label=Tenant ID
		tenantID: string
	}
}
