import "vela/test"

// The trait renders nothing: the connector reads it from the Application's spec. Its status says what it asked for,
// since a trait sees only its own outputs.
_withTrait: {
	definition: "fixtures/deployment"
	context: {name: "frontend", namespace: "shop"}
	parameter: image: "shop:1.4.2"
}

"renders nothing, whatever it is given": test.#ComponentRender & _withTrait & {
	traits: [{definition: "../definitions/backstage", parameter: {
		type:        "website"
		system:      "retail"
		lifecycle:   "production"
		owner:       "group:default/shop-team"
		description: "The shop's storefront"
		title:       "Storefront"
		tags: ["shop", "web"]
		annotations: "github.com/project-slug": "acme/shop"
		labels: tier: "frontend"
		links: [{url: "https://shop.example.com", title: "Shop", icon: "web", type: "website"}]
	}}]
	expect: {
		output: kind: "Deployment"
		outputs: {} @exact()
	}
}

"says what it lists, from what it was given": test.#ComponentStatus & _withTrait & {
	traits: [{definition: "../definitions/backstage", parameter: {type: "website", title: "Storefront", owner: "group:default/shop-team", system: "retail", lifecycle: "production"}}]
	expect: traits: backstage: {
		healthy: true
		message: #"In Backstage's catalog as website "Storefront", owner group:default/shop-team, system retail"#
		details: {type: "website", owner: "group:default/shop-team", system: "retail", lifecycle: "production"} @exact()
	}
}

"with nothing set, says where the rest comes from": test.#ComponentStatus & _withTrait & {
	traits: [{definition: "../definitions/backstage", parameter: {}}]
	expect: traits: backstage: {
		healthy: true
		message: "In Backstage's catalog as its component type, owner and system from the Application"
		details: {type: "component type", owner: "from the Application", system: "from the Application", lifecycle: "default"} @exact()
	}
}

"names the owner alone when that is all it sets": test.#ComponentStatus & _withTrait & {
	traits: [{definition: "../definitions/backstage", parameter: owner: "user:default/jane"}]
	expect: traits: backstage: message: "In Backstage's catalog as its component type, owner user:default/jane, system from the Application"
}

// 1.2.0 took any object as annotations or labels, but the connector reads strings only and dropped the whole trait
// on anything else, silently.
"refuses an annotation that isn't a string": test.#ComponentRender & _withTrait & {
	traits: [{definition: "../definitions/backstage", parameter: annotations: "backstage.io/techdocs-ref": {dir: "."}}]
	expect: error: =~"annotations"
}

"refuses a label that isn't a string": test.#ComponentRender & _withTrait & {
	traits: [{definition: "../definitions/backstage", parameter: labels: tier: 1}]
	expect: error: =~"labels"
}

// Backstage refuses the whole entity for a link with no url.
"refuses a link with no url": test.#ComponentRender & _withTrait & {
	traits: [{definition: "../definitions/backstage", parameter: links: [{title: "Shop"}]}]
	expect: error: =~"url"
}

"keeps 1.2.0's README example working": test.#ComponentRender & _withTrait & {
	traits: [{definition: "../definitions/backstage", parameter: {
		type:        "website"
		lifecycle:   "production"
		owner:       "wonderflow"
		description: "This is the hello world app."
		title:       "Hello World"
		tags: ["hello-world"]
		annotations: {
			"backstage.io/view-url":       "https://github.com/kubevela-contrib/backstage-plugin-kubevela/blob/main/examples/app.yaml"
			"backstage.io/edit-url":       "https://github.com/kubevela-contrib/backstage-plugin-kubevela/edit/main/examples/app.yaml"
			"backstage.io/source-location": "url:https://github.com/kubevela-contrib/backstage-plugin-kubevela"
			"github.com/project-slug":      "kubevela-contrib/backstage-plugin-kubevela"
			"github.com/team-slug":         "kubevela/maintainers"
		}
		labels: velaapp: "demo"
		links: [{url: "https://kubevela.net/", title: "vela-doc", type: "docs"}]
	}}]
	expect: output: kind: "Deployment"
}
