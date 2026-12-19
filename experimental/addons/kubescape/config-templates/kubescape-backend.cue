metadata: {
	name:        "kubescape-backend"
	alias:       "Kubescape Backend"
	description: "The account and access key Kubescape sends scan results to a backend with, as the Secret the kubescape addon's backend.secret names. Create it in vela-system, and the addon copies it into kubescape"
	sensitive:   true
	scope:       "system"
}

template: {
	// The chart mounts these two keys into the scanner and the synchronizer as the backend's credentials.
	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
		}
		type: "Opaque"
		stringData: {
			account:   parameter.account
			accessKey: parameter.accessKey
		}
	}

	parameter: {
		// +usage=The backend's account ID, such as the GUID ARMO Platform shows under Settings
		// +ui:label=Account
		account: =~"^[-_.A-Za-z0-9]{1,128}$"
		// +usage=The agent access key the backend gave for this account
		// +ui:label=Access Key
		// +ui:type=Password
		accessKey: =~"^\\S{8,}$"
	}
}
