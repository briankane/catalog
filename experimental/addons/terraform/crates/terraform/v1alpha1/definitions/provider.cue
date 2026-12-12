provider: {
	type:        "component"
	description: "Gives terraform-controller a cloud's credentials as a Provider, read from a Secret you make another way, such as an ExternalSecret or a sealed Secret. Configurations name it to run with those credentials."
	attributes: {
		workload: {
			definition: {
				apiVersion: "terraform.core.oam.dev/v1beta1"
				kind:       "Provider"
			}
			type: "providers.terraform.core.oam.dev"
		}
		status: {
			customStatus: #"""
				_st: *context.output.status | {}
				_state: *_st.state | ""
				_msg: *_st.message | ""
				_region: *context.output.spec.region | ""
				_ref: context.output.spec.credentials.secretRef
				message: [
					if _state == "ready" && _region != "" {"Ready: \(context.output.spec.provider) in \(_region)"},
					if _state == "ready" {"Ready: \(context.output.spec.provider)"},
					if _state == "" {"Waiting for terraform-controller to check the credentials"},
					if _msg != "" {"Not ready: \(_msg)"},
					"Not ready: terraform-controller can't read credentials from key \(_ref.key) of Secret \(_ref.name)",
				][0]
				"""#
			healthPolicy: #"""
				isHealth: (*context.output.status.state | "") == "ready"
				"""#
			details: #"""
				cloud: context.output.spec.provider
				if context.output.spec.region != _|_ {
					region: context.output.spec.region
				}
				secret: "\(context.output.spec.credentials.secretRef.name)/\(context.output.spec.credentials.secretRef.key)"
				"""#
		}
	}
}
template: {
	output: {
		apiVersion: "terraform.core.oam.dev/v1beta1"
		kind:       "Provider"
		metadata: name: context.name
		spec: {
			provider: parameter.cloud
			if parameter.region != _|_ {region: parameter.region}
			credentials: {
				source: "Secret"
				secretRef: {
					name:      parameter.credentialsSecret.name
					namespace: context.namespace
					key:       parameter.credentialsSecret.key
				}
			}
		}
	}

	parameter: {
		// +usage=The cloud, as terraform-controller names it. custom passes each key of the Secret's YAML to Terraform as an environment variable, for any other provider
		// +ui:label=Cloud
		// +ui:optionLabel=aws:AWS
		// +ui:optionLabel=azure:Azure
		// +ui:optionLabel=gcp:Google Cloud
		// +ui:optionLabel=alibaba:Alibaba Cloud
		// +ui:optionLabel=tencent:Tencent Cloud
		// +ui:optionLabel=baidu:Baidu Cloud
		// +ui:optionLabel=ucloud:UCloud
		// +ui:optionLabel=ec:Elastic Cloud
		// +ui:optionLabel=vsphere:vSphere
		// +ui:optionLabel=huawei:Huawei Cloud
		// +ui:optionLabel=custom:Custom
		cloud: "aws" | "azure" | "gcp" | "alibaba" | "tencent" | "baidu" | "ucloud" | "ec" | "vsphere" | "huawei" | "custom"
		// +usage=Region the cloud resources go in, unless a Configuration names its own
		// +ui:label=Region
		// +ui:placeholder=eu-west-1
		region?: string
		// +usage=The Secret holding the credentials, in the app's namespace. Its key holds YAML in the shape terraform-controller reads for the cloud
		// +ui:label=Credentials Secret
		credentialsSecret: {
			// +usage=The Secret's name
			// +ui:label=Name
			name: string
			// +usage=The key holding the credentials. Default: credentials
			// +ui:label=Key
			key: *"credentials" | string
		}
	}
}
