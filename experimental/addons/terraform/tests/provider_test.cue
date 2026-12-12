import "vela/test"

_prov: {
	definition: "terraform/v1alpha1/provider"
	context: {name: "aws", namespace: "shop", appName: "cloud"}
}

"renders a Provider of its own name, reading its credentials from a Secret in the app's namespace": test.#ComponentRender & _prov & {
	parameter: {cloud: "aws", region: "eu-west-1", credentialsSecret: name: "aws-creds"}
	expect: output: {
		apiVersion: "terraform.core.oam.dev/v1beta1"
		kind:       "Provider"
		metadata: name: "aws"
		spec: {
			provider: "aws"
			region:   "eu-west-1"
			credentials: {source: "Secret", secretRef: {name: "aws-creds", namespace: "shop", key: "credentials"} @exact()}
		} @exact()
	}
}

"reads another key of the Secret, and leaves the region out when none is given": test.#ComponentRender & _prov & {
	parameter: {cloud: "azure", credentialsSecret: {name: "azure-creds", key: "azure.yaml"}}
	expect: output: spec: {
		provider: "azure"
		region?:  _|_
		credentials: secretRef: {name: "azure-creds", namespace: "shop", key: "azure.yaml"}
	}
}

for c in ["aws", "azure", "gcp", "alibaba", "tencent", "baidu", "ucloud", "ec", "vsphere", "huawei", "custom"] {
	"takes cloud \(c)": test.#ComponentRender & _prov & {
		parameter: {cloud: c, credentialsSecret: name: "creds"}
		expect: output: spec: provider: c
	}
}

"refuses a cloud the controller doesn't know": test.#ComponentRender & _prov & {
	parameter: {cloud: "digitalocean", credentialsSecret: name: "creds"}
	expect: error: =~"digitalocean"
}

"healthy once ready": test.#ComponentStatus & _prov & {
	parameter: {cloud: "aws", region: "eu-west-1", credentialsSecret: name: "aws-creds"}
	observed: output: status: state: "ready"
	expect: {
		healthy: true
		message: "Ready: aws in eu-west-1"
		details: {cloud: "aws", region: "eu-west-1", secret: "aws-creds/credentials"} @exact()
	}
}

"healthy once ready, with no region": test.#ComponentStatus & _prov & {
	parameter: {cloud: "custom", credentialsSecret: name: "env"}
	observed: output: status: state: "ready"
	expect: {healthy: true, message: "Ready: custom"}
}

"unhealthy when the controller can't read the credentials, with its message": test.#ComponentStatus & _prov & {
	parameter: {cloud: "aws", credentialsSecret: name: "aws-creds"}
	observed: output: status: {state: "ProviderNotReady", message: "failed to get credentials: the key credentials not found"}
	expect: {healthy: false, message: "Not ready: failed to get credentials: the key credentials not found"}
}

// terraform-controller 0.9.1 drops its own message when it sets the state, so most say nothing.
"unhealthy when not ready and the controller says nothing, naming what it reads": test.#ComponentStatus & _prov & {
	parameter: {cloud: "aws", credentialsSecret: name: "aws-creds"}
	observed: output: status: state: "ProviderNotReady"
	expect: {healthy: false, message: "Not ready: terraform-controller can't read credentials from key credentials of Secret aws-creds"}
}

"not healthy before the controller sees it": test.#ComponentStatus & _prov & {
	parameter: {cloud: "aws", credentialsSecret: name: "aws-creds"}
	observed: output: {}
	expect: {healthy: false, message: "Waiting for terraform-controller to check the credentials"}
}
