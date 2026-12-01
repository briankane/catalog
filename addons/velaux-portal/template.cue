package main

import "list"

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: list.Concat([storeNamespace, [additionalPrivileges, madeInVelaSystem, server, tokenIntegrations], signInGroups])
		policies: list.Concat([madePolicies, storePolicies])
	}
}
