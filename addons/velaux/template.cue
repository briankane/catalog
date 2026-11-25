package main

import "list"

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: list.Concat([[additionalPrivileges, server], signInGroups])
	}
}
