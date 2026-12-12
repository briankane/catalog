import "vela/test"

_cfg: {
	definition: "terraform/v1alpha1/configuration"
	context: {name: "pet-name", namespace: "shop", appName: "shop"}
}

_hcl: """
	resource "random_pet" "name" {}
	output "name" {
	  value = random_pet.name.id
	}
	"""

"renders inline HCL as a Configuration of its own name, using the default Provider": test.#ComponentRender & _cfg & {
	parameter: source: hcl: _hcl
	expect: output: {
		apiVersion: "terraform.core.oam.dev/v1beta2"
		kind:       "Configuration"
		metadata: name: "pet-name"
		spec: {
			hcl: _hcl
			providerRef: {name: "default", namespace: "default"}
			deleteResource: true
			backend: secretSuffix: "shop-pet-name"
		} @exact()
	}
}

"renders a module from git, at a tag, with the git credentials in the app's namespace": test.#ComponentRender & _cfg & {
	parameter: source: git: {
		url:  "https://github.com/example/modules.git"
		path: "aws/s3"
		ref: tag:          "v1.4.0"
		credentialsSecret: "git-creds"
	}
	expect: output: spec: {
		remote: "https://github.com/example/modules.git"
		path:   "aws/s3"
		gitRef: {tag: "v1.4.0"} @exact()
		gitCredentialsSecretReference: {name: "git-creds", namespace: "shop"} @exact()
		hcl?: _|_
	}
}

"renders a module from git at a branch or a commit": test.#ComponentRender & _cfg & {
	parameter: source: git: {url: "https://github.com/example/modules.git", ref: commit: "0a1b2c3"}
	expect: output: spec: {
		remote: "https://github.com/example/modules.git"
		gitRef: {commit: "0a1b2c3"} @exact()
		path?:                          _|_
		gitCredentialsSecretReference?: _|_
	}
}

"refuses a git ref naming more than one of branch, tag and commit": test.#ComponentRender & _cfg & {
	parameter: source: git: {url: "https://github.com/example/modules.git", ref: {branch: "main", tag: "v1"}}
	expect: error: =~"git.ref takes one of branch, tag or commit"
}

"refuses both hcl and git": test.#ComponentRender & _cfg & {
	parameter: source: {hcl: _hcl, git: url: "https://github.com/example/modules.git"}
	expect: error: =~"source takes hcl or git, not both"
}

"variables, region, a named Provider and the connection Secret, always in the app's namespace": test.#ComponentRender & _cfg & {
	parameter: {
		source: hcl: _hcl
		variables: {bucket: "media", tags: {team: "web"}, versioned: true}
		provider: {name: "aws", namespace: "default"}
		region:           "eu-west-1"
		connectionSecret: "media-bucket"
	}
	expect: output: spec: {
		variable: {bucket: "media", tags: {team: "web"}, versioned: true} @exact()
		providerRef: {name: "aws", namespace: "default"} @exact()
		customRegion: "eu-west-1"
		writeConnectionSecretToRef: {name: "media-bucket", namespace: "shop"} @exact()
	}
}

"noCredentials runs without a Provider, for providers such as random that need none": test.#ComponentRender & _cfg & {
	parameter: {source: hcl: _hcl, noCredentials: true}
	expect: output: spec: {
		inlineCredentials: true
		providerRef?:      _|_
	}
}

"refuses noCredentials with a provider set, which the controller would ignore": test.#ComponentRender & _cfg & {
	parameter: {source: hcl: _hcl, noCredentials: true, provider: name: "aws"}
	expect: error: =~"noCredentials runs without a Provider: leave provider out"
}

"deleteResource false keeps the cloud resources when the component goes": test.#ComponentRender & _cfg & {
	parameter: {source: hcl: _hcl, deleteResource: false}
	expect: output: spec: deleteResource: false
}

"forceDelete, job environment, a .terraformrc and registry credentials": test.#ComponentRender & _cfg & {
	parameter: {
		source: hcl: _hcl
		forceDelete: true
		jobEnv: {HTTPS_PROXY: "http://proxy.example.com:3128", TF_LOG: "INFO"}
		terraformRC:         "terraformrc"
		registryCredentials: "registry-creds"
	}
	expect: output: spec: {
		forceDelete: true
		JobEnv: {HTTPS_PROXY: "http://proxy.example.com:3128", TF_LOG: "INFO"} @exact()
		terraformRCConfigMapReference: {name: "terraformrc", namespace: "shop"} @exact()
		terraformCredentialsSecretReference: {name: "registry-creds", namespace: "shop"} @exact()
	}
}

"backend kubernetes keeps the state under a suffix of your own": test.#ComponentRender & _cfg & {
	parameter: {source: hcl: _hcl, backend: kubernetes: secretSuffix: "pets"}
	expect: output: spec: backend: {secretSuffix: "pets"} @exact()
}

"backend s3 keeps the state in a bucket": test.#ComponentRender & _cfg & {
	parameter: {source: hcl: _hcl, backend: s3: {bucket: "tf-state", key: "shop/pet-name.tfstate", region: "eu-west-1"}}
	expect: output: spec: backend: {backendType: "s3", s3: {bucket: "tf-state", key: "shop/pet-name.tfstate", region: "eu-west-1"} @exact()} @exact()
}

"refuses a state suffix past the 63 characters a label holds, naming the way round": test.#ComponentRender & {
	definition: "terraform/v1alpha1/configuration"
	context: {name: "a-component-with-a-rather-long-name-for-its-state", namespace: "a-namespace-with-a-long-name", appName: "shop"}
	parameter: source: hcl: _hcl
	expect: error: =~"set backend.kubernetes.secretSuffix"
}

// The controller's status as it stands once an apply has finished.
_available: {
	metadata: generation: 2
	status: {
		observedGeneration: 2
		apply: {
			state:   "Available"
			message: "Cloud resources are deployed and ready to use"
			region:  "eu-west-1"
			outputs: {name: value: "sensible-gecko", password: value: "s3cr3t-value"}
		}
	}
}

"healthy once Available, naming the region and the outputs, never a value": test.#ComponentStatus & _cfg & {
	parameter: {source: hcl: _hcl, connectionSecret: "pet"}
	observed: output: _available
	expect: {
		healthy: true
		message: "Available in eu-west-1, 2 outputs"
		details: {state: "Available", region: "eu-west-1", outputs: "name, password", connectionSecret: "pet"} @exact()
	}
}

"keeps every output's value out of the status": test.#ComponentStatus & _cfg & {
	parameter: source: hcl: _hcl
	observed: output: _available
	expect: {
		message: !~"s3cr3t-value"
		details: outputs: !~"s3cr3t-value"
	}
}

"not healthy until the controller has seen the latest generation": test.#ComponentStatus & _cfg & {
	parameter: source: hcl: _hcl
	observed: output: {metadata: generation: 3, status: _available.status}
	expect: {healthy: false, message: "Waiting for terraform-controller to see generation 3"}
}

"not healthy before the controller sees it at all": test.#ComponentStatus & _cfg & {
	parameter: source: hcl: _hcl
	observed: output: metadata: generation: 1
	expect: {healthy: false, message: "Waiting for terraform-controller to see generation 1"}
}

for s in ["ApplyFailed", "DestroyFailed", "ConfigurationSpecNotValid", "ProviderNotFound", "ProviderNotReady", "InvalidRegion", "TerraformInitError", "InvalidGitCredentialsSecretReference"] {
	"unhealthy on \(s), with the controller's message": test.#ComponentStatus & _cfg & {
		parameter: source: hcl: _hcl
		observed: output: {
			metadata: generation: 1
			status: {observedGeneration: 1, apply: {state: s, message: "what went wrong"}}
		}
		expect: {healthy: false, message: "\(s): what went wrong"}
	}
}

"progressing while it provisions, with the state's name": test.#ComponentStatus & _cfg & {
	parameter: source: hcl: _hcl
	observed: output: {
		metadata: generation: 1
		status: {observedGeneration: 1, apply: {state: "ProvisioningAndChecking", message: "Cloud resources are being provisioned and provisioning status is checking..."}}
	}
	expect: {healthy: false, message: "ProvisioningAndChecking: Cloud resources are being provisioned and provisioning status is checking..."}
}

"Available with no outputs and no region says so": test.#ComponentStatus & _cfg & {
	parameter: source: hcl: _hcl
	observed: output: {
		metadata: generation: 1
		status: {observedGeneration: 1, apply: {state: "Available", message: "ok"}}
	}
	expect: {healthy: true, message: "Available, no outputs", details: {state: "Available", outputs: ""}}
}
