import "vela/test"

_a: addon: ".."

// --- the CRDs ---

"the CRDs Job applies the Inference Extension's InferencePool and the router's CRDs at 1.1.0, then labels them as the addon's": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^llm-d-crds-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["llm-d-crds-access"]
		properties: {
			cmd: ["sh", "-c", =~"kubectl label crd inferencepools.inference.networking.k8s.io inferenceobjectives.llm-d.ai inferencemodelrewrites.llm-d.ai addons.oam.dev/llm-d=llm-d --overwrite"]
			env: [{name: "HOME"}, {
				name:  "CRDS"
				value: "https://github.com/kubernetes-sigs/gateway-api-inference-extension/releases/download/v1.6.2/v1-manifests.yaml https://github.com/llm-d/llm-d-router/releases/download/v1.1.0/manifests.yaml"
			}, {name: "FIELD_MANAGER", value: "llm-d-addon"}] @exact()
		}
	}] @contains()
}

"version 1.0.0 applies the router's 1.0.0 CRDs, with the same Inference Extension": test.#AddonRender & _a & {
	parameter: version: "1.0.0"
	expect: application: spec: components: [{
		name: =~"^llm-d-crds-"
		properties: env: [_, {
			name:  "CRDS"
			value: "https://github.com/kubernetes-sigs/gateway-api-inference-extension/releases/download/v1.6.2/v1-manifests.yaml https://github.com/llm-d/llm-d-router/releases/download/v1.0.0/manifests.yaml"
		}, _]
	}] @contains()
}

"a release outside 1.0.0 and 1.1.0 is refused": test.#AddonRender & _a & {
	parameter: version: "1.2.0"
	expect: error: =~"version"
}

"crdsURL points the Job at mirrors, a trailing slash or not": test.#AddonRender & _a & {
	parameter: crdsURL: {inferenceExtension: "https://mirror.example.com/gaie/", router: "https://mirror.example.com/llm-d"}
	expect: application: spec: components: [{
		name: =~"^llm-d-crds-"
		properties: env: [_, {
			value: "https://mirror.example.com/gaie/v1.6.2/v1-manifests.yaml https://mirror.example.com/llm-d/v1.1.0/manifests.yaml"
		}, _]
	}] @contains()
}

"a crdsURL that isn't http or https is refused": test.#AddonRender & _a & {
	parameter: crdsURL: router: "file:///etc/passwd"
	expect: error: =~"crdsURL"
}

"the CRDs Job may only apply CRDs": test.#AddonRender & _a & {
	expect: components: "llm-d-crds-access": properties: objects: [{
		kind: "ClusterRole"
		metadata: name: "llm-d-crds"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"]}] @exact()
	}] @contains()
}

"the CRDs deploy between the guard and the check, on the hub": test.#AddonRender & _a & {
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-llm-d", properties: clusters: ["local"]}] @contains()
		workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {
			name: "deploy"
			type: "deploy"
			properties: policies: ["deploy-llm-d", "llm-d-crds"]
		}, {name: "verify"}, {name: "verify-clean-up"}, {name: "crate-llm-d"}] @exact()
	}
}

"clusters installs the CRDs where pools run": test.#AddonRender & _a & {
	parameter: clusters: ["local", "gpu-east"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-llm-d", properties: clusters: ["local", "gpu-east"]}] @contains()
}

"crds=existing leaves the Job out and runs only the checks": test.#AddonRender & _a & {
	parameter: crds: "existing"
	expect: {
		components: "llm-d-crds-access"?: _|_
		application: spec: {
			components: [{name: =~"^llm-d-crds-"}] @contains() @not()
			workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "verify"}, {name: "verify-clean-up"}, {name: "crate-llm-d"}] @exact()
		}
	}
}

// --- the gateway scenario ---

"standalone pools need LeaderWorkerSet alone": test.#AddonRender & _a & {
	expect: plan: {
		scenarios: "envoy-gateway": false
		dependencies: [{name: "leaderworkerset", version: ">=1.0.0"}] @exact()
	}
}

"gateway=envoy-gateway brings the gateway-api and envoy-gateway addons": test.#AddonRender & _a & {
	parameter: gateway: "envoy-gateway"
	expect: plan: {
		scenarios: "envoy-gateway": true
		dependencies: [
			{name: "leaderworkerset", version: ">=1.0.0"},
			{name: "gateway-api", version: ">=1.0.0"},
			{name: "envoy-gateway", version: ">=1.0.0"},
		] @exact()
	}
}

"gateway=existing uses the cluster's Gateway, bringing no gateway addon": test.#AddonRender & _a & {
	parameter: gateway: "existing"
	expect: plan: {
		scenarios: "envoy-gateway": false
		dependencies: [{name: "gateway-api"}] @contains() @not()
	}
}

// --- the crate ---

"ships the crate's two definitions, named as Applications write them": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: "crate-llm-d"
		properties: objects: [{
			spec: components: [{
				name: "llm-d-v1alpha1-defs"
				properties: objects: [
					{kind: "ComponentDefinition", metadata: name: "llm-d-v1alpha1-inference-pool"},
					{kind: "ComponentDefinition", metadata: name: "llm-d-v1alpha1-model-server"},
				] @exact()
			}]
		}]
	}] @contains()
}
