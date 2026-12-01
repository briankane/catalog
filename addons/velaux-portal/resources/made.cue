package main

import "list"

// What the portal writes in vela-system, made empty here: it may not create
// there. No data, so a later apply never resets what it wrote; one made before
// the addon is taken over as it is, and each is kept when the addon is
// disabled.
madeInVelaSystem: {
	type: "k8s-objects"
	name: "velaux-portal-made"
	properties: objects: list.Concat([
		[for s in list.Concat([[_dexConfigSecret], [if _serveTLS {tlsSecret}], [if param["localHub"] {localHubTokenSecret}]]) {
			apiVersion: "v1"
			kind:       "Secret"
			type:       "Opaque"
			metadata: {name: s, namespace: "vela-system"}
		}],
		[{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {name: brandingConfigMap, namespace: "vela-system"}
		}, {
			apiVersion: "coordination.k8s.io/v1"
			kind:       "Lease"
			metadata: {name: "apiserver-lock-release-watches", namespace: "vela-system"}
		}],
	])
}

madePolicies: [{
	type: "take-over"
	name: "take-over-made"
	properties: rules: [{selector: componentNames: ["velaux-portal-made"]}]
}, {
	type: "garbage-collect"
	name: "keep-made"
	properties: rules: [{selector: componentNames: ["velaux-portal-made"], strategy: "never"}]
}]
