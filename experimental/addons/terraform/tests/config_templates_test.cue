import "vela/test"

// The provider templates, one per cloud, each writing the credentials Secret and a Provider in default.
_templates: ["aws", "azure", "gcp", "alibaba", "tencent", "custom"]

"ships a sensitive Config template per cloud, for the whole system": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: configTemplates: {
		for t in _templates {
			"config-template-terraform-provider-\(t)": {
				metadata: {
					namespace: "vela-system"
					labels: "config.oam.dev/scope": "system"
					annotations: "config.oam.dev/sensitive": "true"
				}
				data: template: =~"kind:\\s+\"Provider\""
			}
		}
	}
}
