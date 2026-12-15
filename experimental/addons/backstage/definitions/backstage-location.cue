"backstage-location": {
	alias: ""
	annotations: {
		"definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/catalog/master/examples/backstage/app-location.yaml"
	}
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		// The trait renders nothing, so its status says what it asked the connector for.
		status: {
			customStatus: #"""
				_n: len(*parameter.targets | [])
				message: "Backstage reads \(_n) catalog \([if _n == 1 {"file"}, "files"][0]) from here, by \(*parameter.type | "url")"
				"""#
			healthPolicy: "isHealth: true"
			details: #"""
				type: *parameter.type | "url"
				targets: "\(len(*parameter.targets | []))"
				"""#
		}
	}
	description: "Has Backstage read more catalog files, such as the Groups, Users and APIs a team keeps in git, through a Location entity the connector makes for the component. Their hosts must be in the backstage addon's allowedHosts."
	labels: {}
	type: "trait"
}

template: {
	errs: [if len(parameter.targets) == 0 {"targets needs at least one catalog file for Backstage to read"}]

	parameter: {
		// +usage=How Backstage reads the targets: url, for files over HTTP(S). Default: url
		type: *"url" | string
		// +usage=Not read by the connector; kept so Applications that set it keep working
		system?: string
		// +usage=The catalog files to read, each a URL on a host in the addon's allowedHosts
		// +ui:placeholder=https://raw.githubusercontent.com/acme/catalog/main/groups.yaml
		targets: [...string]
	}
}
