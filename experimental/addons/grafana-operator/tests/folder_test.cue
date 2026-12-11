import "vela/test"

_folder: {
	definition: "../crates/grafana-operator/v1alpha1/definitions/folder"
	context: {name: "shop-folder", namespace: "shop"}
}

"a folder titled for the component": test.#ComponentRender & _folder & {
	parameter: {}
	expect: output: {
		apiVersion: "grafana.integreatly.org/v1beta1"
		kind:       "GrafanaFolder"
		metadata: name: "shop-folder"
		spec: {
			instanceSelector: {matchLabels: {"addons.oam.dev/grafana": "true"} @exact()} @exact()
			allowCrossNamespaceImport: true
			title:                     "shop-folder"
		} @exact()
	}
}

"a titled folder inside another folder component": test.#ComponentRender & _folder & {
	parameter: {title: "Shop", parent: "teams", uid: "shop"}
	expect: output: spec: {title: "Shop", parentFolderRef: "teams", uid: "shop"}
}

"healthy once synchronized": test.#ComponentStatus & _folder & {
	parameter: title: "Shop"
	observed: output: status: conditions: [{type: "FolderSynchronized", status: "True", reason: "ApplySuccessful", message: "Folder was successfully applied to 1 instances", lastTransitionTime: "2026-12-11T10:00:00Z"}]
	expect: {
		healthy: true
		message: "Folder was successfully applied to 1 instances"
	}
}

"unhealthy when its parent doesn't exist": test.#ComponentStatus & _folder & {
	parameter: {title: "Shop", parent: "teams"}
	observed: output: status: conditions: [{type: "NoMatchingFolder", status: "True", reason: "NotFound", message: "parent folder teams not found", lastTransitionTime: "2026-12-11T10:00:00Z"}]
	expect: {
		healthy: false
		message: "NoMatchingFolder: parent folder teams not found"
	}
}

"unhealthy when it took over a folder Grafana already had, as its children can't follow it": test.#ComponentStatus & _folder & {
	parameter: title: "Shop"
	observed: output: status: conditions: [
		{type: "FolderSynchronized", status: "True", reason: "ApplySuccessful", message: "Folder was successfully applied to 1 instances", lastTransitionTime: "2026-12-11T10:00:00Z"},
		{type: "FolderUIDMismatch", status: "True", reason: "FolderUIDInferred", message: "UID was inferred for 1 out of 1 instances: \n- o11y-system/grafana: inferred 993af6f3", lastTransitionTime: "2026-12-11T10:00:00Z"},
	]
	expect: {
		healthy: false
		message: =~"^FolderUIDMismatch: UID was inferred for 1 out of 1 instances"
	}
}
