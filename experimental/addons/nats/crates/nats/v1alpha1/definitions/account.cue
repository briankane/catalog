account: {
	type:        "component"
	alias:       "NATS Account"
	description: "The credentials NACK connects with for this namespace's streams, consumers and stores that name it: a Secret holding a creds file, a user and password, a token or an NKey seed, read by name, never copied. Needs NACK in control-loop mode, as the addon runs it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "jetstream.nats.io/v1beta2"
				kind:       "Account"
			}
			type: "accounts.jetstream.nats.io"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				isHealth: len([for c in *_s.conditions | [] if c.type == "Ready" && c.status == "True" {c}]) > 0 && (*_s.observedGeneration | -1) == (*context.output.metadata.generation | 0)
				"""#
			customStatus: #"""
				import "strings"

				_o: context.output
				_s: *_o.status | {}
				_ready: [for c in *_s.conditions | [] if c.type == "Ready" {c}]
				_current: (*_s.observedGeneration | -1) == (*_o.metadata.generation | 0)
				_with: [
					if _o.spec.creds != _|_ {"the creds in Secret \(_o.spec.creds.secret.name)"},
					if _o.spec.user != _|_ {"the user and password in Secret \(_o.spec.user.secret.name)"},
					if _o.spec.token != _|_ {"the token in Secret \(_o.spec.token.secret.name)"},
					if _o.spec.nkey != _|_ {"the NKey seed in Secret \(_o.spec.nkey.secret.name)"},
					"no credentials",
				][0]
				_to: [if _o.spec.servers != _|_ {", to \(strings.Join(_o.spec.servers, ", "))"}, ""][0]
				message: [
					if len(_ready) == 0 {"Waiting for NACK to take up the account: check that the nats addon runs on this cluster, with NACK in control-loop mode"},
					for c in _ready if c.status == "False" {[if c.message != _|_ if c.message != "" {c.message}, c.reason][0]},
					for c in _ready if c.status != "True" {"Waiting for NACK to take up the account"},
					if !_current {"Waiting for NACK to take up the latest change"},
					"NACK connects for this namespace's objects with \(_with)\(_to)",
				][0]
				"""#
			details: #"""
				import "strings"

				$o: context.output
				$kinds: [for k in ["creds", "user", "token", "nkey"] if $o.spec[k] != _|_ {k}]
				credentials: [for k in $kinds {k}, ""][0]
				secret: [for k in $kinds {$o.spec[k].secret.name}, ""][0]
				servers: strings.Join(*$o.spec.servers | [], ", ")
				"""#
		}
	}
}

template: {
	let C = *parameter.credentials | {}

	output: {
		apiVersion: "jetstream.nats.io/v1beta2"
		kind:       "Account"
		metadata: name: context.name
		spec: {
			name: context.name
			if parameter.servers != _|_ {servers: parameter.servers}
			if C.creds != _|_ {creds: {secret: name: C.creds.secret, file: C.creds.key}}
			if C.user != _|_ {user: {secret: name: C.user.secret, user: C.user.userKey, password: C.user.passwordKey}}
			if C.token != _|_ {token: {secret: name: C.token.secret, token: C.token.key}}
			if C.nkey != _|_ {nkey: {secret: name: C.nkey.secret, seed: C.nkey.key}}
			if parameter.tls != _|_ {
				tls: {secret: name: parameter.tls.secret, ca: parameter.tls.caKey, cert: parameter.tls.certKey, key: parameter.tls.keyKey}
			}
		}
	}

	parameter: {
		// +usage=The Secret, in this namespace, NACK reads the credentials from, and what kind they are. Leave unset for a NATS that takes anyone
		// +ui:label=Credentials
		// +ui:oneOf
		credentials?: close({
			// +usage=A .creds file, as nsc or Synadia Cloud write it: a user's JWT and NKey seed
			// +ui:label=Creds File
			creds: {
				// +usage=The Secret's name
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				secret: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
				// +usage=The key holding the file
				// +ui:label=Key
				key: *"nats.creds" | =~"^[-._a-zA-Z0-9]+$"
			}
		}) | close({
			// +usage=A user and password from the server's auth config
			// +ui:label=User and Password
			user: {
				// +usage=The Secret's name
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				secret: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
				// +usage=The key holding the user
				// +ui:label=User Key
				userKey: *"username" | =~"^[-._a-zA-Z0-9]+$"
				// +usage=The key holding the password
				// +ui:label=Password Key
				passwordKey: *"password" | =~"^[-._a-zA-Z0-9]+$"
			}
		}) | close({
			// +usage=A token from the server's auth config
			// +ui:label=Token
			token: {
				// +usage=The Secret's name
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				secret: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
				// +usage=The key holding the token
				// +ui:label=Key
				key: *"token" | =~"^[-._a-zA-Z0-9]+$"
			}
		}) | close({
			// +usage=An NKey seed, for a user the server's auth config names by its public key
			// +ui:label=NKey
			nkey: {
				// +usage=The Secret's name
				// +ui:label=Secret
				// +ui:optionsFrom=secrets
				secret: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
				// +usage=The key holding the seed
				// +ui:label=Key
				key: *"nkey" | =~"^[-._a-zA-Z0-9]+$"
			}
		})
		// +usage=NATS servers to connect to, for a NATS that isn't the addon's, such as tls://nats.edge.example.com:4222. Default: the addon's
		// +ui:advanced
		// +ui:label=Servers
		servers?: [...=~"^(nats|tls)://[^\\s]+$"]
		// +usage=A Secret in this namespace with a client certificate and the CA to trust, for a NATS served over TLS
		// +ui:advanced
		// +ui:label=TLS
		tls?: {
			// +usage=The Secret's name, such as a kubernetes.io/tls Secret cert-manager issued
			// +ui:label=Secret
			// +ui:optionsFrom=secrets
			secret: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			// +usage=The key holding the CA
			// +ui:label=CA Key
			caKey: *"ca.crt" | =~"^[-._a-zA-Z0-9]+$"
			// +usage=The key holding the certificate
			// +ui:label=Certificate Key
			certKey: *"tls.crt" | =~"^[-._a-zA-Z0-9]+$"
			// +usage=The key holding the private key
			// +ui:label=Private Key Key
			keyKey: *"tls.key" | =~"^[-._a-zA-Z0-9]+$"
		}
	}
}
