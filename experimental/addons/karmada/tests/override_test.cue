import "vela/test"

_o: {
	definition: "karmada/v1alpha1/override"
	context: {name: "web", namespace: "team-a", appName: "shop", appNamespace: "team-a"}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web"}
}

"changes the image's registry on one member, the workload alone": test.#TraitRender & _o & {
	parameter: rules: [{name: "west-mirror", clusters: ["eu-west"], image: registry: "mirror.eu-west.example"}]
	expect: outputs: "karmada-override": {
		apiVersion: "policy.karmada.io/v1alpha1"
		kind:       "OverridePolicy"
		metadata: name: "web"
		spec: {
			resourceSelectors: [{apiVersion: "apps/v1", kind: "Deployment", name: "web"}] @exact()
			overrideRules: [{
				targetCluster: clusterNames: ["eu-west"]
				overriders: {imageOverrider: [{component: "Registry", operator: "replace", value: "mirror.eu-west.example"}]} @exact()
			}] @exact()
		}
	}
}

"sets the tag, arguments, labels, annotations and replicas": test.#TraitRender & _o & {
	parameter: rules: [{
		name: "canary"
		clusters: ["m2"]
		image: tag: "1.30"
		args: {container: "web", add: ["--canary"]}
		labels: track:       "canary"
		annotations: team:   "shop"
		replicas: 1
	}]
	expect: outputs: "karmada-override": spec: overrideRules: [{
		targetCluster: clusterNames: ["m2"]
		overriders: {
			imageOverrider: [{component: "Tag", operator: "replace", value: "1.30"}] @exact()
			argsOverrider: [{containerName: "web", operator: "add", value: ["--canary"]}] @exact()
			labelsOverrider: [{operator: "add", value: track: "canary"}] @exact()
			annotationsOverrider: [{operator: "add", value: team: "shop"}] @exact()
			plaintext: [{path: "/spec/replicas", operator: "replace", value: 1}] @exact()
		} @exact()
	}]
}

"refuses a rule that changes nothing": test.#TraitRender & _o & {
	parameter: rules: [{name: "noop", clusters: ["m1"]}]
	expect: error: =~"rule noop changes nothing"
}

"refuses a rule for no member": test.#TraitRender & _o & {
	parameter: rules: [{name: "none", clusters: [], replicas: 1}]
	expect: error: _
}

"names its rules": test.#TraitStatus & _o & {
	parameter: rules: [{name: "west-mirror", clusters: ["eu-west"], image: registry: "m"}, {name: "canary", clusters: ["m2"], replicas: 1}]
	expect: message: "Overridden on 2 rules: west-mirror, canary"
}

"overrides a workload its component renders unnamed, by the component's name": test.#TraitRender & {
	definition: "karmada/v1alpha1/override"
	context: {name: "web", namespace: "team-a", appName: "shop", appNamespace: "team-a"}
	workload: {apiVersion: "apps/v1", kind: "Deployment"}
	parameter: rules: [{name: "r", clusters: ["m1"], replicas: 1}]
	expect: outputs: "karmada-override": spec: resourceSelectors: [{apiVersion: "apps/v1", kind: "Deployment", name: "web"}] @exact()
}
