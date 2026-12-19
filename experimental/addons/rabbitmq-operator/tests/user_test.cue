import "vela/test"

_u: {
	definition: "rabbitmq-operator/v1alpha1/user"
	context: {name: "orders-api", appName: "orders-messaging", namespace: "orders", appNamespace: "orders"}
	parameter: cluster: {name: "events", namespace: "rabbitmq"}
}
_up: _u & {parameter: permissions: [{vhost: "/", read: "^orders", write: "^orders"}]}

"renders a user the operator makes a password for, named for the component, with its permission in /": test.#ComponentRender & _up & {
	expect: {
		output: {
			kind: "User"
			metadata: name: "orders-api"
			spec: {rabbitmqClusterReference: {name: "events", namespace: "rabbitmq"}, tags: [], usernameFromMeta: true} @exact()
		}
		outputs: {
			"permission-default": {
				kind: "Permission"
				metadata: name: "orders-api-default"
				spec: {
					vhost:         "/"
					userReference: {name: "orders-api"} @exact()
					rabbitmqClusterReference: {name: "events", namespace: "rabbitmq"}
					permissions: {configure: "", write: "^orders", read: "^orders"} @exact()
				} @exact()
			}
		} @exact()
	}
}

"password.secret imports a username and password you made, by Secret name only": test.#ComponentRender & _up & {
	parameter: password: secret: "orders-api-login"
	expect: output: spec: {importCredentialsSecret: {name: "orders-api-login"} @exact(), usernameFromMeta?: _|_}
}

"no password is ever rendered": test.#ComponentRender & _up & {
	parameter: password: secret: "orders-api-login"
	expect: {
		output: spec: password?: _|_
		outputs: [string]: {kind: !="Secret"}
	}
}

"a Permission per vhost, named from it": test.#ComponentRender & _u & {
	parameter: permissions: [{vhost: "/"}, {vhost: "Orders.Prod"}]
	expect: outputs: {
		"permission-default": spec: {vhost: "/", permissions: {configure: "", write: ".*", read: ".*"}}
		"permission-orders-prod": {metadata: name: "orders-api-orders-prod", spec: vhost: "Orders.Prod"}
	} @exact()
}

"no permissions, no Permissions": test.#ComponentRender & _u & {
	parameter: permissions: []
	expect: outputs: {} @exact()
}

"management tags": test.#ComponentRender & _u & {
	parameter: tags: ["management", "monitoring"]
	expect: output: spec: tags: ["management", "monitoring"]
}

"refuses administrator unless allowAdmin": test.#ComponentRender & _u & {
	parameter: tags: ["administrator"]
	expect: error: =~"tags gives the user administrator.*set allowAdmin to mean it"
}

"allowAdmin lets administrator through": test.#ComponentRender & _u & {
	parameter: {tags: ["administrator"], allowAdmin: true}
	expect: output: spec: tags: ["administrator"]
}

"refuses a vhost listed twice": test.#ComponentRender & _u & {
	parameter: permissions: [{vhost: "orders"}, {vhost: "orders"}]
	expect: error: =~"permissions lists vhost orders twice"
}

"refuses two vhosts whose Permissions would share a name": test.#ComponentRender & _u & {
	parameter: permissions: [{vhost: "orders.prod"}, {vhost: "orders-prod"}]
	expect: error: =~"vhosts orders.prod and orders-prod give their Permissions the same name"
}

"healthy once the User and each Permission are Ready, with the credentials Secret's name": test.#ComponentStatus & _up & {
	observed: {
		output: {metadata: generation: 1, status: {observedGeneration: 1, username: "orders-api", conditions: [{type: "Ready", status: "True"}]}}
		outputs: "permission-default": {metadata: generation: 1, status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True"}]}}
	}
	expect: {healthy: true, message: "User ready, with permissions on 1 vhost(s)", details: {secret: "orders-api-user-credentials", username: "orders-api"}}
}

"unhealthy while a Permission waits, naming it": test.#ComponentStatus & _up & {
	observed: {
		output: {metadata: generation: 1, status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True"}]}}
		outputs: "permission-default": {metadata: generation: 1, status: {observedGeneration: 1, conditions: [{type: "Ready", status: "False", reason: "FailedCreateOrUpdate", message: "vhost / not found"}]}}
	}
	expect: {healthy: false, message: "The topology operator can't apply Permission orders-api-default: vhost / not found"}
}
