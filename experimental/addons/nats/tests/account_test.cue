import "vela/test"

_acct: {
	definition: "nats/v1alpha1/account"
	context: {name: "shop-nats", namespace: "shop", appName: "shop"}
}

"an Account naming a creds Secret, read by key": test.#ComponentRender & _acct & {
	parameter: credentials: creds: secret: "shop-nats-creds"
	expect: output: {
		apiVersion: "jetstream.nats.io/v1beta2"
		kind:       "Account"
		metadata: {name: "shop-nats", namespace: "shop"}
		spec: {
			name: "shop-nats"
			creds: {secret: {name: "shop-nats-creds"} @exact(), file: "nats.creds"} @exact()
		} @exact()
	}
}

"a user and password Secret": test.#ComponentRender & _acct & {
	parameter: credentials: user: {secret: "shop-nats-user", userKey: "user", passwordKey: "pass"}
	expect: output: spec: {
		name: "shop-nats"
		user: {secret: name: "shop-nats-user", user: "user", password: "pass"} @exact()
	} @exact()
}

"a user and password Secret, at its default keys": test.#ComponentRender & _acct & {
	parameter: credentials: user: secret: "shop-nats-user"
	expect: output: spec: user: {secret: name: "shop-nats-user", user: "username", password: "password"} @exact()
}

"a token Secret": test.#ComponentRender & _acct & {
	parameter: credentials: token: secret: "shop-nats-token"
	expect: output: spec: token: {secret: name: "shop-nats-token", token: "token"} @exact()
}

"an NKey seed Secret": test.#ComponentRender & _acct & {
	parameter: credentials: nkey: {secret: "shop-nats-nkey", key: "seed"}
	expect: output: spec: nkey: {secret: name: "shop-nats-nkey", seed: "seed"} @exact()
}

"servers and a TLS Secret, for a NATS that isn't the addon's": test.#ComponentRender & _acct & {
	parameter: {
		servers: ["tls://nats.edge.example.com:4222"]
		tls: secret: "edge-tls"
		credentials: creds: secret: "edge-creds"
	}
	expect: output: spec: {
		name: "shop-nats"
		servers: ["tls://nats.edge.example.com:4222"]
		tls: {secret: name: "edge-tls", ca: "ca.crt", cert: "tls.crt", key: "tls.key"} @exact()
		creds: {secret: name: "edge-creds", file: "nats.creds"}
	} @exact()
}

"no credentials connects as NACK does": test.#ComponentRender & _acct & {
	parameter: servers: ["nats://nats.edge.svc:4222"]
	expect: output: spec: {name: "shop-nats", servers: ["nats://nats.edge.svc:4222"]} @exact()
}

"refuses two kinds of credential at once": test.#ComponentRender & _acct & {
	parameter: credentials: {creds: secret: "a", token: secret: "b"}
	expect: error: =~"credentials"
}

"refuses a Secret name Kubernetes can't use": test.#ComponentRender & _acct & {
	parameter: credentials: creds: secret: "Shop_Creds"
	expect: error: =~"Shop_Creds"
}

"refuses a server that isn't a NATS URL": test.#ComponentRender & _acct & {
	parameter: servers: ["https://nats.example.com"]
	expect: error: =~"https://nats\\.example\\.com"
}

_observed: {
	_gen:    *1 | int
	_status: *"True" | string
	_reason: *"Ready" | string
	_msg:    *"Account is ready" | string
	_spec: {...}
	output: {
		metadata: generation: _gen
		spec: _spec
		status: {
			observedGeneration: 1
			conditions: [{type: "Ready", status: _status, reason: _reason, message: _msg, lastTransitionTime: "2026-12-15T10:00:00Z"}]
		}
	}
}

"healthy once NACK has taken it up, naming the Secret it reads": test.#ComponentStatus & _acct & {
	parameter: credentials: creds: secret: "shop-nats-creds"
	observed: _observed & {_spec: {name: "shop-nats", creds: {secret: name: "shop-nats-creds", file: "nats.creds"}}}
	expect: {
		healthy: true
		message: "NACK connects for this namespace's objects with the creds in Secret shop-nats-creds"
		details: {credentials: "creds", secret: "shop-nats-creds", servers: ""}
	}
}

"to other servers, with a user": test.#ComponentStatus & _acct & {
	parameter: credentials: user: secret: "shop-nats-user"
	observed: _observed & {_spec: {name: "shop-nats", servers: ["nats://a:4222", "nats://b:4222"], user: {secret: name: "shop-nats-user", user: "username", password: "password"}}}
	expect: {
		message: "NACK connects for this namespace's objects with the user and password in Secret shop-nats-user, to nats://a:4222, nats://b:4222"
		details: {credentials: "user", secret: "shop-nats-user", servers: "nats://a:4222, nats://b:4222"}
	}
}

"without credentials": test.#ComponentStatus & _acct & {
	parameter: {}
	observed: _observed & {_spec: {name: "shop-nats"}}
	expect: message: "NACK connects for this namespace's objects with no credentials"
}

"unhealthy while it waits on what uses it, as it is deleted": test.#ComponentStatus & _acct & {
	parameter: credentials: creds: secret: "shop-nats-creds"
	observed: _observed & {_spec: {name: "shop-nats", creds: {secret: name: "shop-nats-creds", file: "nats.creds"}}, _status: "False", _reason: "Finalizing", _msg: "Account has dependent resources that must be deleted first"}
	expect: {healthy: false, message: "Account has dependent resources that must be deleted first"}
}

"waiting before NACK reports": test.#ComponentStatus & _acct & {
	parameter: credentials: creds: secret: "shop-nats-creds"
	expect: {healthy: false, message: "Waiting for NACK to take up the account: check that the nats addon runs on this cluster, with NACK in control-loop mode"}
}
