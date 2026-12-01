package main

import "encoding/yaml"

// The server reads the token integrations from this ConfigMap, always made so
// that dropping the last one removes it.
tokenIntegrationsConfigMap: "velaux-portal-token-integrations"
tokenIntegrationsFlag: ["--token-integrations-configmap=" + tokenIntegrationsConfigMap]

tokenIntegrations: {
	type: "k8s-objects"
	name: tokenIntegrationsConfigMap
	properties: objects: [{
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {
			name:      tokenIntegrationsConfigMap
			namespace: "vela-system"
		}
		data: integrations: yaml.Marshal(parameter["tokenIntegrations"])
	}]
}
