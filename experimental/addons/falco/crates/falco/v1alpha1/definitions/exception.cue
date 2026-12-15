import "strings"

exception: {
	type:        "trait"
	alias:       "Falco Exception"
	description: "Stops the named Falco rules alerting on this component's pods, or only on the processes named: a Rulesfile in the falco addon's namespace appending an exception to each rule. Its health is that Rulesfile's, never the workload's."
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		status: {
			healthPolicy: #"""
				_c: *context.outputs.exception | {}
				_s: *_c.status | {}
				isHealth: len([for c in *_s.conditions | [] if c.type == "Programmed" && c.status == "True" {c}]) > 0 && (*_s.observedGeneration | -1) == (*_c.metadata.generation | 0)
				"""#
			customStatus: #"""
				import "strings"

				_o: *context.outputs.exception | {}
				_s: *_o.status | {}
				_ns: *_o.metadata.namespace | *parameter.falcoNamespace | "falco"
				_p: [for c in *_s.conditions | [] if c.type == "Programmed" {c}]
				_deps: [for c in *_s.conditions | [] if c.type == "DependenciesSatisfied" if c.status == "False" {c}]
				_current: (*_s.observedGeneration | -1) == (*_o.metadata.generation | 0)
				_msg: [for c in _p if c.message != _|_ if c.message != "" {c.message}, ""][0]
				message: [
					if len(_p) == 0 {"Waiting for the Falco Operator: check that the falco addon runs on this cluster, in namespace \(_ns)"},
					for d in _deps {"Falco can't load it: \([if d.message != _|_ {d.message}, d.reason][0])"},
					for c in _p if c.status == "False" {[if _msg != "" {_msg}, c.reason][0]},
					for c in _p if c.status != "True" if c.reason == "NoNodesAssigned" {"No Falco runs on the nodes it selects: \(_msg)"},
					for c in _p if c.status != "True" {"Waiting for the Falco nodes to install it: \(_msg)"},
					if !_current {"Waiting for the Falco Operator to take up the latest change"},
					"Falco skips \(context.name)'s pods for \(strings.Join(*parameter.rules | [], ", ")), on every node it runs on",
				][0]
				"""#
			details: #"""
				import "strings"

				$o: *context.outputs.exception | {}
				$s: *$o.status | {}
				$p: [for c in *$s.conditions | [] if c.type == "Programmed" {c.reason}]
				rulesfile: "\(*$o.metadata.namespace | "falco")/\(*$o.metadata.name | "")"
				rules: strings.Join(*parameter.rules | [], ", ")
				reason: [for r in $p {r}, ""][0]
				"""#
		}
	}
}

template: {
	// The component's pods, by the labels KubeVela puts on every pod it makes.
	let Fields = ["k8s.ns.name", "k8s.pod.label[app.oam.dev/name]", "k8s.pod.label[app.oam.dev/component]"]
	let Who = [context.namespace, context.appName, context.name]
	let Procs = *parameter.processes | []

	outputs: exception: {
		apiVersion: "artifact.falcosecurity.dev/v1alpha1"
		kind:       "Rulesfile"
		metadata: {
			name:      "\(context.namespace)-\(context.appName)-\(context.name)-exception"
			namespace: parameter.falcoNamespace
		}
		spec: {
			// After every rules file a rule could come from.
			priority: 80
			inlineRules: [
				{required_engine_version: "0.62.0"},
				// Held back, like the default rules, until Falco reports the container plugin: a new Falco pod refuses to start
				// on a file that names a rule it hasn't loaded yet.
				{required_plugin_versions: [{name: "container", version: "0.4.0"}]},
				for r in parameter.rules {
					rule: r
					exceptions: [{
						name: strings.Join(["vela", for w in Who {w}], "_")
						if len(Procs) == 0 {
							fields: Fields
							values: [Who]
						}
						if len(Procs) > 0 {
							fields: [for f in Fields {f}, "proc.name"]
							values: [for p in Procs {[for w in Who {w}, p]}]
						}
					}]
					override: exceptions: "append"
				},
			]
		}
	}

	parameter: {
		// +usage=The rules to stop alerting on this component's pods, by name, such as Terminal shell in container. Each must be loaded: naming one that isn't stops Falco loading the file, and any change after it
		// +ui:label=Rules
		rules: [string, ...string]
		// +usage=Only these processes, by name, such as vault-agent. Default: any process in the component's pods
		// +ui:label=Processes
		processes?: [...string]
		// +usage=The falco addon's namespace, where the Rulesfile goes, as Falco only reads rules from its own. Default: falco
		// +ui:advanced
		// +ui:label=Falco Namespace
		falcoNamespace: *"falco" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
