import "encoding/yaml"

metadata: {
	name:        "terraform-provider-gcp"
	alias:       "Terraform Provider: Google Cloud"
	description: "Google Cloud credentials for terraform-controller: a Provider in the Config's namespace, reading a service account key kept in this Config's Secret"
	sensitive:   true
	scope:       "system"
}

template: {
	// The credentials as terraform-controller reads them for gcp.
	let Credentials = {
		gcpCredentialsJSON: parameter.credentials
		gcpProject:         parameter.project
	}
	let Labels = {
		"config.oam.dev/catalog":  "velacore-config"
		"config.oam.dev/type":     "terraform-provider"
		"config.oam.dev/provider": "terraform-provider-gcp"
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
			provider: "gcp"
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
		// +usage=The service account's JSON key, as downloaded
		// +ui:label=Service Account Key
		// +ui:type=TextArea
		credentials: string
		// +usage=The project the resources go in
		// +ui:label=Project
		project: string
		// +usage=Region the cloud resources go in, unless a Configuration names its own
		// +ui:label=Region
		// +ui:placeholder=europe-west1
		region: string
	}
}
