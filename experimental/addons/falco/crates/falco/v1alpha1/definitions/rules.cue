rules: {
	type:        "component"
	alias:       "Falco Rules"
	description: "Falco rules of your own, written inline, from an OCI artifact or from a ConfigMap, plus upstream rules to turn off: a Rulesfile in the falco addon's namespace that the Falco Operator installs on every node Falco runs on. Its health says whether every node took it."
	attributes: {
		workload: {
			definition: {
				apiVersion: "artifact.falcosecurity.dev/v1alpha1"
				kind:       "Rulesfile"
			}
			type: "rulesfiles.artifact.falcosecurity.dev"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				isHealth: len([for c in *_s.conditions | [] if c.type == "Programmed" && c.status == "True" {c}]) > 0 && (*_s.observedGeneration | -1) == (*context.output.metadata.generation | 0)
				"""#
			customStatus: #"""
				_o: context.output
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
					"Installed on every node Falco runs on, in \(_ns)/\(*_o.metadata.name | context.name). Falco reloads it within seconds, best effort",
				][0]
				"""#
			details: #"""
				$o: context.output
				$s: *$o.status | {}
				$failed: [for c in *$s.conditions | [] if c.type == "DependenciesSatisfied" if c.status == "False" {c.reason}]
				$p: [for c in *$s.conditions | [] if c.type == "Programmed" {c.reason}]
				rulesfile: "\(*$o.metadata.namespace | "falco")/\(*$o.metadata.name | context.name)"
				priority: "\(*$o.spec.priority | 60)"
				reason: [for r in $failed {r}, for r in $p {r}, ""][0]
				"""#
		}
	}
}

template: {
	let Priority = "EMERGENCY" | "ALERT" | "CRITICAL" | "ERROR" | "WARNING" | "NOTICE" | "INFORMATIONAL" | "DEBUG"
	let Inline = len(*parameter.lists | [])+len(*parameter.macros | [])+len(*parameter.rules | [])+len(*parameter.disable | []) > 0

	output: {
		apiVersion: "artifact.falcosecurity.dev/v1alpha1"
		kind:       "Rulesfile"
		metadata: {
			name:      "\(context.namespace)-\(context.appName)-\(context.name)"
			namespace: parameter.falcoNamespace
		}
		spec: {
			if Inline {
				// Falco needs lists and macros defined before the rules that use them.
				inlineRules: [
					{required_engine_version: parameter.requiredEngineVersion},
					// Held back, like the default rules, until Falco reports the container plugin: a new Falco pod refuses to start
					// on a file that names a rule it hasn't loaded yet.
					{required_plugin_versions: [{name: "container", version: "0.4.0"}]},
					if parameter.lists != _|_ for l in parameter.lists {list: l.name, items: l.items},
					if parameter.macros != _|_ for m in parameter.macros {macro: m.name, condition: m.condition},
					if parameter.rules != _|_ for r in parameter.rules {
						rule:      r.name
						desc:      r.description
						condition: r.condition
						output:    r.output
						priority:  r.priority & Priority
						if r.tags != _|_ {tags: r.tags}
						if r.enabled != _|_ {enabled: r.enabled}
						if r.source != _|_ {source: r.source}
					},
					if parameter.disable != _|_ for d in parameter.disable {rule: d, enabled: false, override: enabled: "replace"},
				]
			}
			if parameter.oci != _|_ {
				ociArtifact: {
					image: {
						repository: parameter.oci.repository
						if parameter.oci.tag != _|_ {tag: parameter.oci.tag}
					}
					registry: {
						name: parameter.oci.registry
						if parameter.oci.credentialsSecret != _|_ {auth: secretRef: name: parameter.oci.credentialsSecret}
					}
				}
			}
			if parameter.configMap != _|_ {configMapRef: name: parameter.configMap}
			priority: parameter.priority
			if parameter.nodeSelector != _|_ {selector: matchLabels: parameter.nodeSelector}
		}
	}

	errs: [if !Inline if parameter.oci == _|_ if parameter.configMap == _|_ {
		"Give the rules: inline as rules, lists, macros or disable, or from oci or configMap"
	}]

	parameter: {
		// +usage=Your rules. Each needs a name, what it means, the condition it matches and the alert it raises. Falco loads them after its own, so a rule here can use Falco's macros and lists
		// +ui:label=Rules
		// +ui:rowKey=name
		rules?: [...{
			// +usage=The rule's name, as alerts carry it. Use an upstream rule's name with enabled false to turn that one off instead, or see disable
			// +ui:label=Name
			// +ui:placeholder=Package manager in container
			name: string & !=""
			// +usage=What the rule is for
			// +ui:label=Description
			description: string & !=""
			// +usage=The Falco condition that raises it, such as spawned_process and container and proc.name in (apt, apk)
			// +ui:label=Condition
			// +ui:type=TextArea
			condition: string & !=""
			// +usage=The alert's text, with fields such as %proc.cmdline and %container.name
			// +ui:label=Output
			// +ui:type=TextArea
			output: string & !=""
			// +usage=How serious it is, as Falco ranks it
			// +ui:label=Priority
			priority: *"WARNING" | "EMERGENCY" | "ALERT" | "CRITICAL" | "ERROR" | "NOTICE" | "INFORMATIONAL" | "DEBUG"
			// +usage=Tags to filter and route on, such as container or mitre_execution
			// +ui:label=Tags
			tags?: [...string]
			// +usage=Set false to load the rule switched off
			// +ui:label=Enabled
			enabled?: bool
			// +usage=The event source the rule reads. Default: syscall
			// +ui:advanced
			// +ui:label=Source
			source?: string
		}]
		// +usage=Lists of values your rules use by name, such as a list of package managers
		// +ui:label=Lists
		// +ui:rowKey=name
		lists?: [...{
			// +usage=The list's name
			// +ui:label=Name
			name: string & !=""
			// +usage=Its items
			// +ui:label=Items
			items: [...string]
		}]
		// +usage=Macros: named conditions your rules use, such as package_manager_run
		// +ui:label=Macros
		// +ui:rowKey=name
		macros?: [...{
			// +usage=The macro's name
			// +ui:label=Name
			name: string & !=""
			// +usage=The condition it stands for
			// +ui:label=Condition
			// +ui:type=TextArea
			condition: string & !=""
		}]
		// +usage=Upstream rules to turn off, by name, such as Clear Log Activities. Each must be loaded: naming one that isn't stops Falco loading the file, and any change after it
		// +ui:label=Disable Rules
		disable?: [...string]
		// +usage=Rules from an OCI artifact, as falcoctl publishes them. The artifact declares what Falco version it needs
		// +ui:label=OCI Artifact
		oci?: {
			// +usage=The artifact's repository on its registry
			// +ui:label=Repository
			// +ui:placeholder=falcosecurity/rules/falco-rules
			repository: string & !=""
			// +usage=Its tag or digest. Default: latest
			// +ui:label=Tag
			// +ui:placeholder=latest
			tag?: string
			// +usage=The registry's host. Default: ghcr.io
			// +ui:label=Registry
			registry: *"ghcr.io" | string
			// +usage=A Secret in the falco addon's namespace with the registry's username and password keys
			// +ui:label=Credentials Secret
			credentialsSecret?: string
		}
		// +usage=A ConfigMap in the falco addon's namespace holding rules under the key rules.yaml. It must declare required_engine_version itself
		// +ui:label=ConfigMap
		configMap?: string
		// +usage=The Falco engine version the inline rules need, for the operator to refuse them to an older Falco. Falco 0.44 has engine 0.62.0, Falco 0.45 has 0.65.0
		// +ui:advanced
		// +ui:label=Required Engine Version
		requiredEngineVersion: *"0.62.0" | =~"^[0-9]+\\.[0-9]+\\.[0-9]+$"
		// +usage=When Falco loads these among the other rules files, from 0 to 99: lower first. Default: 60, after the addon's default rules at 50 to 52 and before exceptions at 80
		// +ui:advanced
		// +ui:label=Load Order
		priority: *60 | int & >=0 & <=99
		// +usage=Install only on nodes with these labels. Default: every node Falco runs on
		// +ui:advanced
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=The falco addon's namespace, where the Rulesfile goes, as Falco only reads rules from its own. Default: falco
		// +ui:advanced
		// +ui:label=Falco Namespace
		falcoNamespace: *"falco" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	}
}
