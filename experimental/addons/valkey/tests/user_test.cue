import "vela/test"

_u: {
	definition: "valkey/v1alpha1/user"
	context: {name: "orders", appName: "orders", namespace: "valkey", appNamespace: "valkey"}
}

"renders an ACL user of the cluster, reading and writing every key without the admin commands, its password generated": test.#ComponentRender & _u & {
	parameter: cluster: "cache"
	expect: output: {
		apiVersion: "hyperspike.io/v1"
		kind:       "ValkeyUser"
		metadata: name: "orders"
		spec: {
			valkeyRef: {name: "cache"} @exact()
			keys: ["~*"] @exact()
			commands: ["+@read", "+@write", "-@admin", "-@dangerous"] @exact()
		} @exact()
	}
}

"keys, commands, channels and rules narrow what it may do": test.#ComponentRender & _u & {
	parameter: {
		cluster: "cache"
		username: "orders-api"
		keys: ["~orders:*", "%R~catalog:*"]
		commands: ["+@read", "+set", "-@dangerous"]
		channels: ["&orders.*"]
		rules: ["(~logs:* +@read)"]
	}
	expect: output: spec: {
		username: "orders-api"
		keys: ["~orders:*", "%R~catalog:*"] @exact()
		commands: ["+@read", "+set", "-@dangerous"] @exact()
		channels: ["&orders.*"] @exact()
		rules: ["(~logs:* +@read)"] @exact()
	}
}

"password names the Secret holding it, by name and key only": test.#ComponentRender & _u & {
	parameter: {cluster: "cache", password: secret: "orders-password"}
	expect: output: spec: passwordSecret: {name: "orders-password", key: "password"} @exact()
}

"refuses the default user, which is the operator's": test.#ComponentRender & _u & {
	parameter: {cluster: "cache", username: "default"}
	expect: error: =~"username default is the operator's"
}

"refuses +@all unless allowAdmin says so": test.#ComponentRender & _u & {
	parameter: {cluster: "cache", commands: ["+@all"]}
	expect: error: =~"commands grants \\+@all, which lets the user run the server's administrative commands"
}

"refuses +@admin and +@dangerous too": test.#ComponentRender & _u & {
	parameter: {cluster: "cache", commands: ["+@read", "+@dangerous"]}
	expect: error: =~"commands grants \\+@dangerous"
}

"allowAdmin lets +@admin through": test.#ComponentRender & _u & {
	parameter: {cluster: "cache", commands: ["+@admin"], allowAdmin: true}
	expect: output: spec: commands: ["+@admin"] @exact()
}

"refuses a command that neither allows nor denies": test.#ComponentRender & _u & {
	parameter: {cluster: "cache", commands: ["@read"]}
	expect: error: _
}

// --- status ---

_live: {
	_gen: *1 | int
	metadata: {name: "orders", namespace: "valkey", generation: _gen}
	spec: {valkeyRef: name: "cache", username: "orders-api"}
	status: {
		observedGeneration: 1
		secretName:         "orders-valkey-user"
		username:           "orders-api"
		conditions: [{type: "Ready", status: "True", reason: "Ready"}, {type: "Accepted", status: "True"}, {type: "SecretReady", status: "True"}]
	}
}

"healthy once the user is Ready, naming its Secret": test.#ComponentStatus & _u & {
	parameter: cluster: "cache"
	observed: output: _live
	expect: {
		healthy: true
		message: "Ready: password in Secret orders-valkey-user"
		details: {username: "orders-api", secret: "orders-valkey-user", cluster: "cache"}
	}
}

"names the operator's Secret before the status carries it": test.#ComponentStatus & _u & {
	parameter: cluster: "cache"
	observed: output: {
		metadata: {name: "orders", namespace: "valkey", generation: 1}
		spec: valkeyRef: name: "cache"
		status: {observedGeneration: 1, conditions: [{type: "Ready", status: "True", reason: "Ready"}]}
	}
	expect: message: "Ready: password in Secret orders-valkey-user"
}

"unhealthy until the operator takes up the spec": test.#ComponentStatus & _u & {
	parameter: cluster: "cache"
	observed: output: _live & {_gen: 2}
	expect: healthy: false
}

"unhealthy when Valkey refuses its rules, saying why": test.#ComponentStatus & _u & {
	parameter: cluster: "cache"
	observed: output: {
		metadata: {name: "orders", namespace: "valkey", generation: 1}
		status: {observedGeneration: 1, conditions: [{type: "Ready", status: "False", reason: "NotAccepted"}, {type: "Accepted", status: "False", message: "Error in ACL SETUSER modifier '+nope': Unknown command"}]}
	}
	expect: {healthy: false, message: "Valkey refused the user's rules: Error in ACL SETUSER modifier '+nope': Unknown command"}
}

"unhealthy while not Ready, saying why": test.#ComponentStatus & _u & {
	parameter: cluster: "cache"
	observed: output: {
		metadata: {name: "orders", namespace: "valkey", generation: 1}
		status: {observedGeneration: 1, conditions: [{type: "Ready", status: "False", reason: "ValkeyNotReady", message: "Valkey cache isn't ready"}]}
	}
	expect: {healthy: false, message: "ValkeyNotReady: Valkey cache isn't ready"}
}

"unhealthy before the operator reports anything": test.#ComponentStatus & _u & {
	parameter: cluster: "cache"
	observed: output: metadata: {name: "orders", namespace: "valkey", generation: 1}
	expect: {healthy: false, message: "Waiting for the operator to make the user"}
}
