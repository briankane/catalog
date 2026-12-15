backstage: {
	alias: ""
	annotations: {
		"definition.oam.dev/example-url": "https://raw.githubusercontent.com/kubevela/catalog/master/examples/backstage/app.yaml"
	}
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		// The trait renders nothing, so its status says what it asked the connector for: a trait sees only its own
		// outputs, never what Backstage made of them.
		status: {
			// parameter here is as written, without its defaults.
			customStatus: #"""
				import "strings"

				_owner: *parameter.owner | ""
				_system: *parameter.system | ""
				_parts: [
					[if parameter.type != _|_ {"In Backstage's catalog as \(parameter.type)"}, "In Backstage's catalog as its component type"][0] +
					[if parameter.title != _|_ {" \"\(parameter.title)\""}, ""][0],
					if _owner == "" && _system == "" {"owner and system from the Application"},
					if _owner != "" {"owner \(_owner)"},
					if _owner == "" && _system != "" {"owner from the Application"},
					if _owner != "" && _system == "" {"system from the Application"},
					if _system != "" {"system \(_system)"},
				]
				message: strings.Join(_parts, ", ")
				"""#
			healthPolicy: "isHealth: true"
			details: #"""
				type: *parameter.type | "component type"
				owner: *parameter.owner | "from the Application"
				system: *parameter.system | "from the Application"
				lifecycle: *parameter.lifecycle | "default"
				"""#
		}
	}
	description: "Lists the component in Backstage's catalog with the type, owner, lifecycle, links and annotations given here. The connector the backstage addon runs reads the trait from the Application; it renders nothing."
	labels: {}
	type: "trait"
}

template: {
	#EntityLink: {
		// +usage=The link's address. Needed: Backstage refuses the whole entity for a link without one
		// +ui:placeholder=https://shop.example.com
		url?: string
		// +usage=The link's text. Default: the address
		title?: string
		// +usage=An icon Backstage knows by name, such as docs, dashboard, github or web
		icon?: string
		// +usage=What kind of link it is, to group links by, such as docs or runbook
		type?: string
	}

	errs: [for i, l in *parameter.links | [] if l.url == _|_ {
		"links[\(i)] needs a url: Backstage refuses the whole entity for a link without one"
	}]

	parameter: {
		// +usage=The entity's type in Backstage, such as service, website or library. Default: the component's type, such as webservice
		// +ui:placeholder=service
		type?: string
		// +usage=The Backstage System it belongs to. Default: the Application's, which is the Application itself unless it is annotated backstage.oam.dev/system
		system?: string
		// +usage=Its lifecycle stage, such as experimental, production or deprecated. Default: default
		// +ui:placeholder=production
		lifecycle?: string
		// +usage=Who owns it, as a Backstage entity reference such as group:default/shop-team or user:default/jane. Default: the Application's backstage.oam.dev/owner annotation, else group:default/kubevela
		// +ui:placeholder=group:default/shop-team
		owner?: string
		// +usage=A sentence on what it is, shown on its page in Backstage
		description?: string
		// +usage=The name Backstage shows for it. Default: the component's name
		title?: string
		// +usage=Tags to find it by in Backstage. Default: the Application's backstage.oam.dev/tags annotation
		tags?: [...string]
		// +usage=Annotations for the entity, such as Backstage's well-known ones (github.com/project-slug, backstage.io/techdocs-ref), by key. They are added to those taken from the Application and win over them, including the Kubernetes tab's backstage.io/kubernetes-label-selector
		annotations?: [string]: string
		// +usage=Labels for the entity, by key. Default: the Application's labels
		labels?: [string]: string
		// +usage=Links shown on its page in Backstage, beside the link to the Application in VelaUX
		// +ui:rowKey=url
		// +ui:itemLabel=title
		links?: [...#EntityLink]
	}
}
