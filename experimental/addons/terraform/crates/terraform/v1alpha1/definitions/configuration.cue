configuration: {
	type:        "component"
	description: "Applies Terraform or OpenTofu HCL, written inline or kept in git, as a terraform-controller Configuration, and writes its outputs to a Secret your workloads read. Healthy once the apply has finished for the latest change."
	attributes: {
		workload: {
			definition: {
				apiVersion: "terraform.core.oam.dev/v1beta2"
				kind:       "Configuration"
			}
			type: "configurations.terraform.core.oam.dev"
		}
		status: {
			customStatus: #"""
				_st: *context.output.status | {}
				_gen: *context.output.metadata.generation | 0
				_seen: (*_st.observedGeneration | 0) >= _gen && _gen > 0
				_state: *_st.apply.state | ""
				_msg: *_st.apply.message | ""
				_region: *_st.apply.region | ""
				_outputs: *_st.apply.outputs | {}
				_n: len([for k, _ in _outputs {k}])
				_failed: ["ApplyFailed", "DestroyFailed", "ConfigurationSpecNotValid", "ProviderNotFound", "ProviderNotReady", "InvalidRegion", "TerraformInitError", "InvalidGitCredentialsSecretReference", "InvalidTerraformCredentialsSecretReference", "InvalidTerraformRCConfigMapReference", "InvalidTerraformCredentialsHelperConfigMapReference"]
				_where: [if _region != "" {" in \(_region)"}, ""][0]
				_count: [if _n == 0 {"no outputs"}, if _n == 1 {"1 output"}, "\(_n) outputs"][0]
				message: [
					if !_seen {"Waiting for terraform-controller to see generation \(_gen)"},
					if _state == "Available" {"Available\(_where), \(_count)"},
					if _state == "" {"Waiting for terraform-controller to start"},
					if _msg == "" {_state},
					"\(_state): \(_msg)",
				][0]
				"""#
			healthPolicy: #"""
				_st: *context.output.status | {}
				_gen: *context.output.metadata.generation | 0
				isHealth: _gen > 0 && (*_st.observedGeneration | 0) >= _gen && (*_st.apply.state | "") == "Available"
				"""#
			details: #"""
				import (
					"list"
					"strings"
				)
				_st: *context.output.status | {}
				_apply: *_st.apply | {}
				state: *_apply.state | ""
				if _apply.region != _|_ if _apply.region != "" {
					region: _apply.region
				}
				_names: list.SortStrings([for k, _ in *_apply.outputs | {} {k}])
				if len(_names) > 0 {
					outputs: strings.Join(_names, ", ")
				}
				if context.output.spec.writeConnectionSecretToRef != _|_ {
					connectionSecret: context.output.spec.writeConnectionSecretToRef.name
				}
				"""#
		}
	}
}
template: {
	// The default backend keeps state in vela-system by suffix alone, so two namespaces' Configurations of one name
	// would share it.
	let Suffix = [
		if parameter.backend != _|_ if parameter.backend.kubernetes != _|_ if parameter.backend.kubernetes.secretSuffix != _|_ {parameter.backend.kubernetes.secretSuffix},
		"\(context.namespace)-\(context.name)",
	][0]
	let S3 = parameter.backend != _|_ && parameter.backend.s3 != _|_

	output: {
		apiVersion: "terraform.core.oam.dev/v1beta2"
		kind:       "Configuration"
		metadata: name: context.name
		spec: {
			if parameter.source.hcl != _|_ {hcl: parameter.source.hcl}
			if parameter.source.git != _|_ {
				remote: parameter.source.git.url
				if parameter.source.git.path != _|_ {path: parameter.source.git.path}
				if parameter.source.git.ref != _|_ {gitRef: parameter.source.git.ref}
				if parameter.source.git.credentialsSecret != _|_ {
					gitCredentialsSecretReference: {name: parameter.source.git.credentialsSecret, namespace: context.namespace}
				}
			}
			if parameter.variables != _|_ {variable: parameter.variables}
			if parameter.noCredentials {inlineCredentials: true}
			if !parameter.noCredentials {
				providerRef: {
					name:      *parameter.provider.name | "default"
					namespace: *parameter.provider.namespace | "default"
				}
			}
			if parameter.region != _|_ {customRegion: parameter.region}
			if parameter.connectionSecret != _|_ {
				writeConnectionSecretToRef: {name: parameter.connectionSecret, namespace: context.namespace}
			}
			deleteResource: parameter.deleteResource
			if parameter.forceDelete != _|_ {forceDelete: parameter.forceDelete}
			if parameter.jobEnv != _|_ {JobEnv: parameter.jobEnv}
			if parameter.terraformRC != _|_ {
				terraformRCConfigMapReference: {name: parameter.terraformRC, namespace: context.namespace}
			}
			if parameter.registryCredentials != _|_ {
				terraformCredentialsSecretReference: {name: parameter.registryCredentials, namespace: context.namespace}
			}
			if !S3 {backend: secretSuffix: Suffix}
			if S3 {
				backend: {
					backendType: "s3"
					s3: {
						bucket: parameter.backend.s3.bucket
						key:    parameter.backend.s3.key
						if parameter.backend.s3.region != _|_ {region: parameter.backend.s3.region}
					}
				}
			}
		}
	}

	errs: [
		if parameter.source.hcl != _|_ if parameter.source.git != _|_ {"source takes hcl or git, not both"},
		if parameter.source.hcl == _|_ if parameter.source.git == _|_ {"source takes hcl or git"},
		if parameter.source.git != _|_ if parameter.source.git.ref != _|_ if len([for k, _ in parameter.source.git.ref {k}]) != 1 {"git.ref takes one of branch, tag or commit"},
		if parameter.noCredentials if parameter.provider != _|_ {"noCredentials runs without a Provider: leave provider out"},
		if parameter.backend != _|_ if parameter.backend.kubernetes != _|_ if parameter.backend.s3 != _|_ {"backend takes kubernetes or s3, not both"},
		// Terraform's kubernetes backend labels the state Secret with the suffix, and a label value holds 63 characters.
		if !S3 if len(Suffix) > 63 {"the state Secret's suffix, \(Suffix), is longer than the 63 characters a label holds: set backend.kubernetes.secretSuffix"},
	]

	parameter: {
		// +usage=The HCL to apply: written here, or a module kept in git
		// +ui:label=Source
		// +ui:oneOf
		source: {
			// +usage=Terraform or OpenTofu HCL, applied as written. Never put credentials in it: it is stored in the Application. Use a Provider instead
			// +ui:label=HCL
			// +ui:type=TextArea
			hcl?: string
			// +usage=A module in a git repository
			// +ui:label=Git
			git?: {
				// +usage=The repository's URL, https or ssh
				// +ui:label=URL
				// +ui:placeholder=https://github.com/example/modules.git
				url: string
				// +usage=Folder in the repository holding the module. Default: the repository's root
				// +ui:label=Path
				// +ui:placeholder=aws/s3
				path?: string
				// +usage=What to check out: one of branch, tag or commit. Default: the repository's default branch
				// +ui:label=Ref
				ref?: {
					// +usage=A branch
					// +ui:label=Branch
					branch?: string
					// +usage=A tag
					// +ui:label=Tag
					tag?: string
					// +usage=A commit hash
					// +ui:label=Commit
					commit?: string
				}
				// +usage=Secret in the app's namespace with the credentials to clone it: identity and known_hosts for ssh, or a .git-credentials file for https
				// +ui:label=Credentials Secret
				credentialsSecret?: string
			}
		}
		// +usage=Values for the module's variables, by name. Never credentials: they are stored in the Application
		// +ui:label=Variables
		// +ui:type=YAML
		variables?: {...}
		// +usage=The Provider holding the cloud credentials the apply runs with. Default: default in namespace default, which Configs made from the terraform-provider templates write when named default
		// +ui:label=Provider
		provider?: {
			// +usage=The Provider's name. Default: default
			// +ui:label=Name
			// +ui:placeholder=default
			name?: string
			// +usage=The Provider's namespace. Default: default
			// +ui:label=Namespace
			// +ui:placeholder=default
			namespace?: string
		}
		// +usage=Run with no Provider, for a module whose providers need no credentials, such as random or null
		// +ui:label=No Credentials
		noCredentials: *false | bool
		// +usage=Cloud region, over the Provider's
		// +ui:label=Region
		// +ui:placeholder=eu-west-1
		region?: string
		// +usage=Name of a Secret to write the module's outputs to, in the app's namespace, for workloads to read with secretKeyRef
		// +ui:label=Connection Secret
		connectionSecret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=Destroy the cloud resources when the component goes. Set false to leave them and their state behind. Default: true
		// +ui:label=Delete Resources
		deleteResource: *true | bool
		// +usage=Let the Configuration go even when its destroy can't run, leaving whatever it made
		// +ui:advanced
		// +ui:label=Force Delete
		forceDelete?: bool
		// +usage=Where the state is kept
		// +ui:advanced
		// +ui:label=State Backend
		// +ui:oneOf
		backend?: {
			// +usage=A Secret in vela-system, the default
			// +ui:label=Kubernetes
			kubernetes?: {
				// +usage=The state Secret is tfstate-default-(suffix). Default: the app's namespace and the component's name, joined by a hyphen
				// +ui:label=Secret Suffix
				secretSuffix?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
			}
			// +usage=An S3 bucket, reached with the Provider's AWS credentials
			// +ui:label=S3
			s3?: {
				// +usage=The bucket
				// +ui:label=Bucket
				bucket: string
				// +usage=The state's key in the bucket
				// +ui:label=Key
				// +ui:placeholder=shop/database.tfstate
				key: string
				// +usage=The bucket's region. Default: the Provider's
				// +ui:label=Region
				region?: string
			}
		}
		// +usage=Environment variables for the Terraform Jobs, such as HTTPS_PROXY or TF_LOG. Never credentials: they are stored in the Application
		// +ui:advanced
		// +ui:label=Job Environment
		jobEnv?: [string]: string
		// +usage=ConfigMap in the app's namespace holding a .terraformrc, such as one pointing at a provider mirror
		// +ui:advanced
		// +ui:label=Terraform RC ConfigMap
		terraformRC?: string
		// +usage=Secret in the app's namespace holding a credentials.tfrc.json for a private registry
		// +ui:advanced
		// +ui:label=Registry Credentials Secret
		registryCredentials?: string
	}
}
