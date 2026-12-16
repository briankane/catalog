egress: {
	type:        "trait"
	description: "Lets a kagent 1.x agent or sandbox reach the origins named, through Agent Substrate's egress gateway, which adds each origin's credential on the way out so the sandbox never holds it. Renders an EgressPolicy <component>-egress."
	attributes: {
		appliesToWorkloads: ["agents.api.kagent.dev", "sandboxtemplates.api.kagent.dev"]
		podDisruptive: false
		// Whether kagent admitted the policy shows on the component, as its EgressPoliciesApplied condition.
		status: {
			customStatus: #"""
				_dests: parameter.destinations
				_creds: len([for d in _dests if d.credential != _|_ || d.actorJwt != _|_ {d}])
				message: "Allows \(len(_dests)) origin\([if len(_dests) != 1 {"s"}, ""][0])\([if _creds > 0 {", injects \(_creds) credential\([if _creds != 1 {"s"}, ""][0])"}, ""][0])"
				"""#
			details: #"""
				import "strings"
				policy:  "\(context.name)-egress"
				origins: strings.Join([for d in parameter.destinations {d.origin}], ", ")
				"""#
		}
	}
}

template: {
	_name: "\(context.name)-egress"

	errs: [
		for d in parameter.destinations if d.credential != _|_ && d.actorJwt != _|_ {
			"destination \(d.origin) takes credential or actorJwt: choose one"
		},
		if context.output.spec.egressPolicyRefs != _|_ for r in context.output.spec.egressPolicyRefs if r.name != _name {
			"this component names EgressPolicy \(r.name) already: put every destination in one kagent/v2alpha1/egress trait"
		},
	]

	outputs: policy: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "EgressPolicy"
		metadata: name: _name
		spec: destinations: [for d in parameter.destinations {
			origin: d.origin
			if d.credential != _|_ {
				authentication: {
					header: d.credential.header
					if d.credential.prefix != _|_ {prefix: d.credential.prefix}

					// A reference only: the gateway reads the Secret, and the value is never in the Application.
					secretKeyRef: {name: d.credential.secret.name, key: d.credential.secret.key}
				}
			}
			if d.actorJwt != _|_ {
				authentication: actorJwt: {
					audiences: d.actorJwt.audiences
					if d.actorJwt.expirationSeconds != _|_ {expirationSeconds: d.actorJwt.expirationSeconds}
				}
			}
		}]
	}

	patch: spec: egressPolicyRefs: [{name: _name}]

	parameter: {
		// +usage=Origins the agent may reach, each a scheme, host and optional port, such as https://api.github.com or https://*.example.com. Everything else is refused
		// +ui:label=Destinations
		// +ui:rowKey=origin
		// +ui:itemLabel=origin
		destinations: [...{
			// +usage=Scheme, host and optional port; a leading *. matches every subdomain
			// +ui:label=Origin
			// +ui:placeholder=https://api.github.com
			origin: string & =~"^https?://"
			// +usage=A credential the gateway adds to each request, read from a Secret in this namespace that Agent Substrate's credential access lets it read
			// +ui:label=Credential
			credential?: {
				// +usage=Header to set, such as Authorization
				// +ui:label=Header
				// +ui:placeholder=Authorization
				header: string & =~"^[!#$%&'*+.^_|~0-9A-Za-z-]+$"
				// +usage=Text before the value, such as "Bearer "
				// +ui:label=Prefix
				prefix?: string
				// +usage=The Secret key holding the value
				// +ui:label=Secret
				secret: {
					// +usage=Name of the Secret
					// +ui:label=Name
					// +ui:type=SecretSelect
					name: string
					// +usage=Key in the Secret
					// +ui:label=Key
					// +ui:type=SecretKeySelect
					key: string
				}
			}
			// +usage=Instead of a Secret, a short-lived token naming the agent, which the origin verifies against Agent Substrate's issuer
			// +ui:advanced
			// +ui:label=Actor JWT
			actorJwt?: {
				// +usage=Audiences the token is for
				// +ui:label=Audiences
				audiences: [string, ...string]
				// +usage=How long the token lasts, in seconds
				// +ui:label=Expiration Seconds
				expirationSeconds?: int & >=600
			}
		}] & [_, ...]
	}
}
