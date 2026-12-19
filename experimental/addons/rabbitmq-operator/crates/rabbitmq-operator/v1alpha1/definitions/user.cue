import (
	"regexp"
	"strings"
)

user: {
	type:        "component"
	alias:       "RabbitMQ User"
	description: "A user on a RabbitMQ cluster and its permissions on each vhost. The topology operator generates its password, or takes one from a Secret you made, and writes both to the Secret <name>-user-credentials, which apps read by name. No password ever passes through the Application."
	attributes: {
		workload: {
			definition: {apiVersion: "rabbitmq.com/v1beta1", kind: "User"}
			type: "users.rabbitmq.com"
		}
		status: {
			healthPolicy: #"""
				$all: [*context.output | {}, for _, p in *context.outputs | {} {p}]
				$ready: [for o in $all if (*o.status.observedGeneration | 0) >= (*o.metadata.generation | 0) if len([for c in *o.status.conditions | [] if c.type == "Ready" if c.status == "True" {c}]) > 0 {o}]
				isHealth: len($ready) == len($all)
				"""#
			customStatus: #"""
				$all: [*context.output | {}, for _, p in *context.outputs | {} {p}]
				$why: [for o in $all for c in *o.status.conditions | [] if c.type == "Ready" if c.status == "False" {"\(*o.kind | "") \(*o.metadata.name | ""): \([if c.message != _|_ {c.message}, if c.reason != _|_ {c.reason}, "no reason given"][0])"}]
				$waiting: [for o in $all if len([for c in *o.status.conditions | [] if c.type == "Ready" if c.status == "True" {c}]) == 0 {"\(*o.kind | "") \(*o.metadata.name | "")"}]
				message: [
					if len($why) > 0 {"The topology operator can't apply \($why[0])"},
					if len($waiting) > 0 {"Waiting for the topology operator: \($waiting[0])"},
					"User ready, with permissions on \(len($all) - 1) vhost(s)",
				][0]
				"""#
			details: #"""
				$o: *context.output | {}
				secret: "\(*$o.metadata.name | "")-user-credentials"
				username: *$o.status.username | ""
				"""#
		}
	}
}

template: {
	let Ref = {
		name: parameter.cluster.name
		if parameter.cluster.namespace != _|_ {namespace: parameter.cluster.namespace}
	}
	// A Permission's name from its vhost: / is the default vhost.
	let Slug = {
		vhost: string
		out:   [if vhost == "/" {"default"}, strings.Trim(regexp.ReplaceAll("[^a-z0-9]+", strings.ToLower(vhost), "-"), "-")][0]
	}

	output: {
		apiVersion: "rabbitmq.com/v1beta1"
		kind:       "User"
		metadata: name: context.name
		spec: {
			rabbitmqClusterReference: Ref
			tags:                     parameter.tags
			if parameter.password.secret != _|_ {importCredentialsSecret: name: parameter.password.secret}
			if parameter.password.secret == _|_ {usernameFromMeta: true}
		}
	}

	outputs: {
		for p in parameter.permissions {
			"permission-\((Slug & {vhost: p.vhost}).out)": {
				apiVersion: "rabbitmq.com/v1beta1"
				kind:       "Permission"
				metadata: name: "\(context.name)-\((Slug & {vhost: p.vhost}).out)"
				spec: {
					vhost:                    p.vhost
					userReference: name:      context.name
					rabbitmqClusterReference: Ref
					permissions: {configure: p.configure, write: p.write, read: p.read}
				}
			}
		}
	}

	let Slugs = [for p in parameter.permissions {(Slug & {vhost: p.vhost}).out}]
	errs: [
		if !parameter.allowAdmin for t in parameter.tags if t == "administrator" {"tags gives the user administrator, which may change every user and vhost on the broker: set allowAdmin to mean it"},
		for i, a in parameter.permissions for j, b in parameter.permissions if i < j && a.vhost == b.vhost {"permissions lists vhost \(a.vhost) twice"},
		for i, a in Slugs for j, b in Slugs if i < j && a == b if parameter.permissions[i].vhost != parameter.permissions[j].vhost {"vhosts \(parameter.permissions[i].vhost) and \(parameter.permissions[j].vhost) give their Permissions the same name: rename one"},
	]

	parameter: {
		// +usage=The RabbitMQ cluster: its cluster component. One in another namespace must list this one in its shareWith
		// +ui:label=Cluster
		cluster: {
			// +usage=The cluster component's name
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Its namespace. Default: the Application's
			// +ui:label=Namespace
			namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		}
		// +usage=Where the user's password comes from: the topology operator generates one, with the component's name as the username, or takes both from a Secret you made
		// +ui:label=Password
		// +ui:oneOf
		password: *{} | {
			// +usage=Name of a Secret in the Application's namespace holding the keys username and password
			// +ui:label=Secret
			// +ui:type=SecretSelect
			secret?: string
		}
		// +usage=Management tags: management and monitoring open the HTTP API and its UI, policymaker lets the user set policies. None leaves the user to messaging alone
		// +ui:label=Tags
		tags: *[] | [..."management" | "policymaker" | "monitoring" | "administrator" | "impersonator"]
		// +usage=Allow the administrator tag
		// +ui:advanced
		// +ui:label=Allow Administrator
		allowAdmin: *false | bool
		// +usage=What the user may do in each vhost, as regular expressions over the names of the queues and exchanges
		// +ui:label=Permissions
		// +ui:rowKey=vhost
		// +ui:itemLabel=vhost
		permissions: *[] | [...{
			// +usage=The vhost
			// +ui:label=Vhost
			vhost: *"/" | string & !=""
			// +usage=Which queues and exchanges the user may declare and delete. Default: none
			// +ui:label=Configure
			configure: *"" | string
			// +usage=Which the user may publish to. Default: all
			// +ui:label=Write
			write: *".*" | string
			// +usage=Which the user may consume from and bind. Default: all
			// +ui:label=Read
			read: *".*" | string
		}]
	}
}
