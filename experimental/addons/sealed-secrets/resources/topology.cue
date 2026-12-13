package main

import "encoding/json"

// The Secret the controller writes for a SealedSecret, which VelaUX's resource tree shows under it: KubeVela never
// applies the Secret, so the tree finds it only through this rule.
_topology: {
	name: "sealed-secrets-topology"
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      "sealed-secrets-topology"
			namespace: "vela-system"
			labels: {
				"rules.oam.dev/resources":       "true"
				"rules.oam.dev/resource-format": "json"
			}
		}
		data: rules: json.Marshal([{
			parentResourceType: {group: "bitnami.com", kind: "SealedSecret"}
			childrenResourceType: [{apiVersion: "v1", kind: "Secret"}]
		}])
	}]
}
