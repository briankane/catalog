import (
	"vela/ql"
)

parameter: {
	appName?: string
	appNs?:   string
}

secretList: ql.#List & {
	resource: {
		apiVersion: "v1"
		kind:       "Secret"
	}
	filter: {
		matchingLabels: {
			"created-by": "terraform-controller"
			if parameter.appNs != _|_ {
				"app.oam.dev/namespace": parameter.appNs
			}
			if parameter.appName != _|_ {
				"app.oam.dev/name": parameter.appName
			}
		}
	}
}

status: {
	if secretList.err == _|_ {
		// Each Secret's name, labels and key names: what VelaUX offers to pick,
		// never what the keys hold.
		secrets: [for s in secretList.list.items {
			apiVersion: s.apiVersion
			kind:       s.kind
			metadata: {
				name:      s.metadata.name
				namespace: s.metadata.namespace
				if s.metadata.labels != _|_ {
					labels: s.metadata.labels
				}
			}
			data: {
				if s.data != _|_ {
					for k, _ in s.data {
						(k): ""
					}
				}
			}
		}]
	}
	if secretList.err != _|_ {
		error: secretList.err
	}
}
