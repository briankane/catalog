user: {
	type:        "component"
	alias:       "Valkey User"
	description: "An ACL user of a Valkey in the same namespace, with only the keys, channels and commands it is granted, for one application. Its password is one the operator generates into a Secret, or one from a Secret you name: the component never holds it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "hyperspike.io/v1"
				kind:       "ValkeyUser"
			}
			type: "valkeyusers.hyperspike.io"
		}
		status: {
			healthPolicy: #"""
				$o: *context.output | {}
				$gen: *$o.metadata.generation | 0
				$seen: *$o.status.observedGeneration | 0
				$ready: [for c in *$o.status.conditions | [] if c.type == "Ready" if c.status == "True" {c}]
				isHealth: $seen >= $gen && len($ready) > 0
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$conds: *$o.status.conditions | []
				$ready: [for c in $conds if c.type == "Ready" {c}]
				$refused: [for c in $conds if c.type == "Accepted" if c.status == "False" {c}]
				message: [
					if len($refused) > 0 {"Valkey refused the user's rules: \([if $refused[0].message != _|_ {$refused[0].message}, if $refused[0].reason != _|_ {$refused[0].reason}, "see kubectl describe valkeyuser"][0])"},
					if len($ready) > 0 if $ready[0].status == "True" {"Ready: password in Secret \([if $o.status.secretName != _|_ {$o.status.secretName}, if $o.metadata.name != _|_ {"\($o.metadata.name)-valkey-user"}, ""][0])"},
					if len($ready) > 0 {"\(*$ready[0].reason | "NotReady"): \(*$ready[0].message | "waiting for the operator")"},
					"Waiting for the operator to make the user",
				][0]
				"""#
			details: #"""
				$o: *context.output | {}
				username: [if $o.status.username != _|_ {$o.status.username}, if $o.spec.username != _|_ {$o.spec.username}, *$o.metadata.name | ""][0]
				secret: *$o.status.secretName | ""
				cluster: *$o.spec.valkeyRef.name | ""
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "hyperspike.io/v1"
		kind:       "ValkeyUser"
		metadata: name: context.name
		spec: {
			valkeyRef: name: parameter.cluster
			if parameter.username != _|_ {username: parameter.username}
			if parameter.password != _|_ {passwordSecret: {name: parameter.password.secret, key: parameter.password.key}}
			keys:     parameter.keys
			commands: parameter.commands
			if parameter.channels != _|_ {channels: parameter.channels}
			if parameter.rules != _|_ {rules: parameter.rules}
		}
	}

	errs: [
		if parameter.username != _|_ if parameter.username == "default" {"username default is the operator's: the cluster's own password is for it. Name the user something else"},
		for c in parameter.commands if c =~ "^\\+@(all|admin|dangerous)$" if !parameter.allowAdmin {"commands grants \(c), which lets the user run the server's administrative commands (CONFIG, ACL, FLUSHALL): set allowAdmin to mean it"},
	]

	parameter: {
		// +usage=The Valkey the user is for: a cluster component's name, in the same namespace
		// +ui:label=Cluster
		cluster: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The ACL user's name. Default: the component's name
		// +ui:label=Username
		username?: =~"^[A-Za-z0-9][A-Za-z0-9._@:-]*$"
		// +usage=The Secret holding the user's password, in the same namespace. Default: the operator generates one into a Secret named for the component with -valkey-user on the end, beside the username, host, port and a URI
		// +ui:label=Password Secret
		password?: {
			// +usage=Name of the Secret
			// +ui:label=Secret
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=Key of the password in it. Default: password
			// +ui:label=Key
			key: *"password" | string
		}
		// +usage=Key patterns the user may use: ~orders:* reads and writes them, %R~orders:* reads only, %W~orders:* writes only. Default: every key
		// +ui:label=Keys
		keys: *["~*"] | [...=~"^\\S+$"]
		// +usage=Commands and categories allowed and denied, in order, such as +@read, +get or -@dangerous. Default: reads and writes, without the admin and dangerous commands
		// +ui:label=Commands
		commands: *["+@read", "+@write", "-@admin", "-@dangerous"] | [...=~"^[+-]\\S+$"]
		// +usage=Pub/Sub channel patterns the user may use, such as &orders.*. Default: none
		// +ui:label=Channels
		channels?: [...=~"^\\S+$"]
		// +usage=Raw ACL rules applied after keys, channels and commands, such as a selector (~logs:* +@read). Rules that set the password or turn the user on or off are refused by the operator
		// +ui:advanced
		// +ui:label=Rules
		rules?: [...string]
		// +usage=Let commands grant +@all, +@admin or +@dangerous, which run the server's administrative commands
		// +ui:advanced
		// +ui:label=Allow Admin
		allowAdmin: *false | bool
	}
}
