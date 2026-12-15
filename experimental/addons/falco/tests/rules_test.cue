import "vela/test"

_rules: {
	definition: "falco/v1alpha1/rules"
	context: {name: "shell-rules", namespace: "platform", appName: "falco-rules"}
}

_rule: {
	name:        "Package manager in container"
	description: "A package manager ran inside a container, which should be built with what it needs"
	condition:   "spawned_process and container and proc.name in (apt, apt-get, apk, yum, dnf)"
	output:      "Package manager run in a container (command=%proc.cmdline container=%container.name)"
	priority:    "WARNING"
}

"inline rules in the Falco namespace, lists then macros then rules, after the default rules": test.#ComponentRender & _rules & {
	parameter: {
		lists: [{name: "package_managers", items: ["apt", "apt-get", "apk"]}]
		macros: [{name: "package_manager_run", condition: "spawned_process and proc.name in (package_managers)"}]
		rules: [_rule & {tags: ["container", "mitre_persistence"]}]
	}
	expect: output: {
		apiVersion: "artifact.falcosecurity.dev/v1alpha1"
		kind:       "Rulesfile"
		// Every Application's rules share the Falco namespace, so the name carries the Application's namespace too.
		metadata: {name: "platform-falco-rules-shell-rules", namespace: "falco"}
		spec: {
			inlineRules: [
				{required_engine_version: "0.62.0"},
				{required_plugin_versions: [{name: "container", version: "0.4.0"}]},
				{list: "package_managers", items: ["apt", "apt-get", "apk"]},
				{macro: "package_manager_run", condition: "spawned_process and proc.name in (package_managers)"},
				{
					rule:      "Package manager in container"
					desc:      "A package manager ran inside a container, which should be built with what it needs"
					condition: "spawned_process and container and proc.name in (apt, apt-get, apk, yum, dnf)"
					output:    "Package manager run in a container (command=%proc.cmdline container=%container.name)"
					priority:  "WARNING"
					tags: ["container", "mitre_persistence"]
				},
			] @exact()
			priority: 60
		} @exact()
	}
}

"disable turns off upstream rules by name": test.#ComponentRender & _rules & {
	parameter: disable: ["Clear Log Activities", "Search Private Keys or Passwords"]
	expect: output: spec: {
		inlineRules: [
			{required_engine_version: "0.62.0"},
			{required_plugin_versions: [{name: "container", version: "0.4.0"}]},
			{rule: "Clear Log Activities", enabled: false, override: enabled: "replace"},
			{rule: "Search Private Keys or Passwords", enabled: false, override: enabled: "replace"},
		] @exact()
	}
}

"a rule switched off, and one for another source": test.#ComponentRender & _rules & {
	parameter: rules: [_rule & {enabled: false}, {
		name:        "Audit"
		description: "An audit event"
		condition:   "ka.verb=create"
		output:      "Created %ka.target.name"
		priority:    "NOTICE"
		source:      "k8s_audit"
	}]
	expect: output: spec: inlineRules: [
		_,
		_,
		{rule: "Package manager in container", enabled: false},
		{rule: "Audit", source: "k8s_audit"},
	]
}

"requiredEngineVersion for rules that need a newer Falco": test.#ComponentRender & _rules & {
	parameter: {rules: [_rule], requiredEngineVersion: "0.65.0"}
	expect: output: spec: inlineRules: [{required_engine_version: "0.65.0"}, {required_plugin_versions: [_]}, _]
}

"rules from an OCI artifact, on ghcr.io unless told, with registry credentials by Secret name": test.#ComponentRender & _rules & {
	parameter: oci: {repository: "acme/falco-rules", tag: "1.2.0", credentialsSecret: "acme-registry"}
	expect: output: {
		spec: {
			ociArtifact: {
				image: {repository: "acme/falco-rules", tag: "1.2.0"}
				registry: {name: "ghcr.io", auth: secretRef: name: "acme-registry"}
			} @exact()
			priority: 60
		} @exact()
	}
}

"rules from an OCI artifact on another registry, without credentials": test.#ComponentRender & _rules & {
	parameter: oci: {repository: "security/rules", tag: "2", registry: "registry.example.com"}
	expect: output: spec: ociArtifact: {
		image: {repository: "security/rules", tag: "2"}
		registry: {name: "registry.example.com"} @exact()
	}
}

"rules from a ConfigMap in the Falco namespace": test.#ComponentRender & _rules & {
	parameter: configMap: "team-rules"
	expect: output: {
		spec: {configMapRef: name: "team-rules", priority: 60} @exact()
	}
}

"priority, node selector and Falco namespace": test.#ComponentRender & _rules & {
	parameter: {
		rules: [_rule]
		priority: 75
		nodeSelector: "node.kubernetes.io/pool": "pci"
		falcoNamespace: "security"
	}
	expect: output: {
		metadata: namespace: "security"
		spec: {
			priority: 75
			selector: matchLabels: "node.kubernetes.io/pool": "pci"
		}
	}
}

"refuses rules with nothing in them": test.#ComponentRender & _rules & {
	parameter: {}
	expect: error: =~"Give the rules: inline as rules, lists, macros or disable, or from oci or configMap"
}

"refuses a priority outside 0 to 99": test.#ComponentRender & _rules & {
	parameter: {rules: [_rule], priority: 100}
	expect: error: =~"100"
}

"refuses a rule priority Falco doesn't know": test.#ComponentRender & _rules & {
	parameter: rules: [{name: "x", description: "x", condition: "evt.type=open", output: "x", priority: "SEVERE"}]
	expect: error: =~"SEVERE"
}

_observed: {
	_conditions: [...{...}]
	_gen: *1 | int
	output: {
		metadata: generation: 1
		spec: priority:       60
		status: {observedGeneration: _gen, conditions: _conditions}
	}
}

_programmed: [
	{type: "Programmed", status: "True", reason: "Programmed", message: "Artifact programmed on all assigned nodes"},
	{type: "DependenciesSatisfied", status: "True", reason: "DependenciesSatisfied", message: "All requirements satisfied"},
]

"healthy once installed on every Falco node, saying reloads are best effort": test.#ComponentStatus & _rules & {
	parameter: rules: [_rule]
	observed: _observed & {_conditions: _programmed}
	expect: {
		healthy: true
		message: "Installed on every node Falco runs on, in falco/platform-falco-rules-shell-rules. Falco reloads it within seconds, best effort"
		details: {rulesfile: "falco/platform-falco-rules-shell-rules", priority: "60", reason: "Programmed"}
	}
}

"unhealthy with the operator's reason when Falco can't take it": test.#ComponentStatus & _rules & {
	parameter: {rules: [_rule], requiredEngineVersion: "99.0.0"}
	observed: _observed & {_conditions: [
		{type: "Programmed", status: "False", reason: "ProgramFailed", message: "DependenciesSatisfied is False (failing nodes: k3d-falco-server-0)"},
		{type: "DependenciesSatisfied", status: "False", reason: "DependenciesNotSatisfied", message: "engine version 0.65.0 does not satisfy required 99.0.0 (failing nodes: k3d-falco-server-0)"},
	]}
	expect: {
		healthy: false
		message: "Falco can't load it: engine version 0.65.0 does not satisfy required 99.0.0 (failing nodes: k3d-falco-server-0)"
		details: reason: "DependenciesNotSatisfied"
	}
}

"unhealthy with Programmed's own message for any other failure": test.#ComponentStatus & _rules & {
	parameter: oci: repository: "acme/rules"
	observed: _observed & {_conditions: [
		{type: "Programmed", status: "False", reason: "ProgramFailed", message: "OCIArtifactProgrammed is False: pull failed: unauthorized (failing nodes: n1)"},
	]}
	expect: {
		healthy: false
		message: "OCIArtifactProgrammed is False: pull failed: unauthorized (failing nodes: n1)"
	}
}

"waiting when no Falco runs on the nodes it selects": test.#ComponentStatus & _rules & {
	parameter: {rules: [_rule], nodeSelector: pool: "none"}
	observed: _observed & {_conditions: [{type: "Programmed", status: "Unknown", reason: "NoNodesAssigned", message: "No nodes are assigned to this artifact."}]}
	expect: {
		healthy: false
		message: "No Falco runs on the nodes it selects: No nodes are assigned to this artifact."
	}
}

"waiting while the nodes install it": test.#ComponentStatus & _rules & {
	parameter: rules: [_rule]
	observed: _observed & {_conditions: [{type: "Programmed", status: "Unknown", reason: "Pending", message: "Waiting for Programmed status from all assigned nodes"}]}
	expect: {
		healthy: false
		message: "Waiting for the Falco nodes to install it: Waiting for Programmed status from all assigned nodes"
	}
}

"waiting while a change is not yet taken up": test.#ComponentStatus & _rules & {
	parameter: rules: [_rule]
	observed: _observed & {_conditions: _programmed, _gen: 0}
	expect: {
		healthy: false
		message: "Waiting for the Falco Operator to take up the latest change"
	}
}

"waiting before the operator reports, naming where it should run": test.#ComponentStatus & _rules & {
	parameter: rules: [_rule]
	observed: output: metadata: generation: 1
	expect: {
		healthy: false
		message: "Waiting for the Falco Operator: check that the falco addon runs on this cluster, in namespace falco"
	}
}
