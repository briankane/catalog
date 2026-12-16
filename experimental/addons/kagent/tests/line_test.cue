import ( "vela/test"

	// Picking the line: 0.10 by default, kagent 1.x on Agent Substrate with line 1.x.
)

_one: {
	addon: ".."
	parameter: line: "1.x"
}

// The identity a crate install stamps on each of the kagent crate's v2alpha1 definitions.
_crate2: {
	kind:  string
	_name: string
	metadata: {
		name: "kagent-v2alpha1-\(_name)"
		labels: {
			"definition.oam.dev/crate":             "kagent"
			"definition.oam.dev/crate-api-version": "v2alpha1"
			"definition.oam.dev/name":              _name
		}
	}
	spec: {crate: "kagent", apiVersion: "v2alpha1"}
}

"by default the line is 0.10: kagent 0.10.7 and the v1alpha1 definitions, exactly as the 1.x addon rendered them": test.#AddonRender & {
	addon: ".."
	expect: {
		plan: scenarios: {"kagent-0": true, "kagent-1": false, "kagent-1-chart": false}
		components: {
			"kagent-crds": {properties: chart: version: "0.10.7", dependsOn?: _|_}
			kagent: properties: {
				chart: version: "0.10.7"
				// Every value the default sends, and nothing more.
				values: {
					providers: {default: "openAI"}
					"k8s-agent": enabled:            false
					"kgateway-agent": enabled:       false
					"istio-agent": enabled:          false
					"promql-agent": enabled:         false
					"observability-agent": enabled:  false
					"argo-rollouts-agent": enabled:  false
					"helm-agent": enabled:           false
					"cilium-policy-agent": enabled:  false
					"cilium-manager-agent": enabled: false
					"cilium-debug-agent": enabled:   false
					"grafana-mcp": enabled:          false
					"kagent-tools": {replicaCount: 1, rbac: {readOnly: true}, tools: {args: ["--read-only"]}}
					kmcp: {controller: {replicaCount: 1}}
					controller: {replicas: 1}
					ui: {replicas: 1}
					database: {postgres: {bundled: {storage: "500Mi"}}}
				} @exact()
			}
			"kagent-resource-topology": type: "k8s-objects"
			"kagent-namespace"?: _|_
		}
		application: spec: workflow: {
			steps: [{type: "kagent-substrate-check"}] @contains() @not()
		}
	}
}

"line 1.x installs kagent 1.0.2 and the v2alpha1 definitions, not the v1alpha1 ones": test.#AddonRender & _one & {
	expect: {
		plan: scenarios: {"kagent-0": false, "kagent-1": true, "kagent-1-chart": true}
		components: {
			"kagent-crds": {
				type: "helmchart"
				properties: chart: {source: "oci://ghcr.io/kagent-dev/kagent/helm/kagent-crds", version: "1.0.2"}
				dependsOn: ["kagent-namespace"]
			}
			kagent: {
				dependsOn: ["kagent-crds"]
				properties: chart: {source: "oci://ghcr.io/kagent-dev/kagent/helm/kagent", version: "1.0.2"}
			}
			"crate-kagent": properties: objects: [{
				metadata: name: "crate-kagent"
				spec: components: [{
					name: "kagent-v2alpha1-defs"
					properties: objects: [
						_crate2 & {kind: "ComponentDefinition", _name: "agent-template"},
						_crate2 & {kind: "ComponentDefinition", _name: "agent"},
						_crate2 & {kind: "TraitDefinition", _name: "egress"},
						_crate2 & {kind: "ComponentDefinition", _name: "harness"},
						_crate2 & {kind: "TraitDefinition", _name: "mcp-endpoint"},
						_crate2 & {kind: "ComponentDefinition", _name: "mcp-remote"},
						_crate2 & {kind: "ComponentDefinition", _name: "model"},
						_crate2 & {kind: "ComponentDefinition", _name: "sandbox-template"},
						_crate2 & {kind: "TraitDefinition", _name: "tool-access"},
					]
				}]
			}]
			// No Deployment per Agent on 1.x, so no tree rules for one.
			"kagent-resource-topology"?:  _|_
			"kagent-shared-tool-server"?: _|_
		}
	}
}

"line 1.x needs the agent-substrate addon, and Kubernetes 1.35 or later for the chart": test.#AddonRender & _one & {
	expect: plan: {
		dependencies: [{name: "agent-substrate", version: ">=1.0.0"}] @contains()
	}
}

"line 0.10 needs no agent-substrate": test.#AddonRender & {
	addon: ".."
	expect: plan: dependencies?: _|_
}

"line 1.x labels kagent's namespace for the Substrate API and never deletes it": test.#AddonRender & _one & {
	expect: {
		components: "kagent-namespace": {
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "v1"
				kind:       "Namespace"
				metadata: {name: "kagent", labels: "ate.dev/api-access": "true"}
			}]
		}
		application: spec: {
			policies: [{
				type: "garbage-collect"
				properties: {
					rules: [{selector: componentNames: ["kagent-namespace"], strategy: "never"}] @contains()
				}
			}, {
				type: "take-over"
				properties: rules: [{selector: componentNames: ["kagent-namespace"]}]
			}] @contains()
		}
	}
}

"line 1.x checks Agent Substrate is up before it deploys": test.#AddonRender & _one & {
	expect: {
		application: spec: workflow: steps: [
			{name: "install-owners"},
			{name: "substrate-check", type: "kagent-substrate-check"},
			{name: "namespace", type: "deploy", properties: policies: ["kagent-namespace-only", "deploy-kagent"]},
			{name: "database", type: "deploy", properties: policies: ["kagent-database", "deploy-kagent-database"]},
			{name: "deploy", type: "deploy", properties: policies: ["kagent-components", "deploy-kagent"]},
			{name: "crate-kagent"},
		]
		application: spec: {
			policies: [{name: "kagent-components", type: "override"}] @contains()
		}
		definitions: WorkflowStepDefinition: "kagent-substrate-check": _
	}
}

"line 1.x with chartInstall false still checks nothing and installs the definitions alone": test.#AddonRender & _one & {
	parameter: chartInstall: false
	expect: {
		application: spec: {
			components: [{type: "helmchart"}] @contains() @not()
		}
		components: "crate-kagent": type: "k8s-objects"
		application: spec: workflow: {
			steps: [{type: "kagent-substrate-check"}] @contains() @not()
		}
	}
}

"line 1.x sends the chart the Substrate settings the addon designs": test.#AddonRender & _one & {
	expect: components: kagent: properties: values: {
		providers: default: "openAI"
		controller: {replicas: 1, substrateClientCertificate: enabled: true, pdb?: _|_, metrics?: _|_}
		ui: {replicas: 1, enabled?: _|_}
		"kagent-tools": {replicaCount: 1, rbac: readOnly: true, tools: args: ["--read-only"]}
		substrateWorkerPool: {
			create:       true
			sandboxClass: "gvisor"
			replicas:     1
			workerImage:  "ghcr.io/kagent-dev/substrate/ateworker-gvisor:v1.0.1"
			template?:    _|_
		}
		harnesses: {
			enabled:          true
			snapshotLocation: "s3://ate-snapshots/kagent/"
			kagent: enabled: true
			claude: enabled: false
			codex: enabled:  false
		}
		config: {
			runtimeDefaults: {cpu: "1", memory: "1Gi"}
			database: {owner: role: "kagent_owner", readWrite: role: "kagent_readwrite", schema: "kagent", vectorEnabled?: _|_}
		}
		database: postgres: {
			// The CloudNativePG cluster's role Secrets.
			ownerConnectionStringSecretRef: {name: "kagent-postgres-owner", key: "uri"}
			readWriteConnectionStringSecretRef: {name: "kagent-postgres-readwrite", key: "uri"}
			clientCertificate: enabled: false
		}
		// 0.10's settings stay out.
		kmcp?:          _|_
		"k8s-agent"?:   _|_
		"grafana-mcp"?: _|_
		database: postgres: bundled?: _|_
	}
}

"line 1.x maps workers onto the default WorkerPool": test.#AddonRender & _one & {
	parameter: workers: {
		class:    "microvm"
		replicas: 3
		image:    "registry.example.com/ateworker-microvm:v1.0.1"
		resources: requests: {cpu: "2", memory: "4Gi"}
		nodeSelector: pool: "sandboxes"
		tolerations: [{key: "ate.dev/sandboxClass", operator: "Exists", effect: "NoSchedule"}]
	}
	expect: components: kagent: properties: values: substrateWorkerPool: {
		sandboxClass: "microvm"
		replicas:     3
		workerImage:  "registry.example.com/ateworker-microvm:v1.0.1"
		template: {
			resources: requests: {cpu: "2", memory: "4Gi"}
			nodeSelector: pool: "sandboxes"
			tolerations: [{key: "ate.dev/sandboxClass", operator: "Exists", effect: "NoSchedule"}]
		}
	}
}

"line 1.x defaults the worker image to the class's": test.#AddonRender & _one & {
	parameter: workers: class: "microvm"
	expect: components: kagent: properties: values: substrateWorkerPool: workerImage: "ghcr.io/kagent-dev/substrate/ateworker-microvm:v1.0.1"
}

"line 1.x runs the harnesses named": test.#AddonRender & _one & {
	parameter: harnesses: ["kagent", "claude", "codex"]
	expect: components: kagent: properties: values: harnesses: {enabled: true, kagent: enabled: true, claude: enabled: true, codex: enabled: true}
}

"line 1.x runs no harness when none is named": test.#AddonRender & _one & {
	parameter: harnesses: []
	expect: components: kagent: properties: values: harnesses: {enabled: false}
}

"line 1.x takes a snapshot location and runtime sizes": test.#AddonRender & _one & {
	parameter: {snapshotLocation: "s3://agents/kagent/", runtimeDefaults: {cpu: "500m", memory: "2Gi"}}
	expect: components: kagent: properties: values: {
		harnesses: snapshotLocation: "s3://agents/kagent/"
		config: runtimeDefaults: {cpu: "500m", memory: "2Gi"}
	}
}

"line 1.x names the external database's Secrets, roles and schema": test.#AddonRender & _one & {
	parameter: database: provider: "external"
	parameter: database: external: {
		ownerSecret:       "pg-owner"
		readWriteSecret:   "pg-rw"
		ownerRole:         "agents_owner"
		readWriteRole:     "agents_rw"
		schema:            "agents"
		clientCertificate: true
	}
	expect: components: kagent: properties: values: {
		database: postgres: {
			ownerConnectionStringSecretRef: name:     "pg-owner"
			readWriteConnectionStringSecretRef: name: "pg-rw"
			clientCertificate: enabled:               true
		}
		config: database: {owner: role: "agents_owner", readWrite: role: "agents_rw", schema: "agents"}
	}
}

"line 1.x turns on agent memory in the database": test.#AddonRender & _one & {
	parameter: memory: true
	expect: components: kagent: properties: values: config: database: vectorEnabled: true
}

"line 1.x can leave out the UI": test.#AddonRender & _one & {
	parameter: ui: false
	expect: components: kagent: properties: values: ui: enabled: false
}

"line 1.x shares the tool server through the chart's own RemoteMCPServer": test.#AddonRender & _one & {
	parameter: toolServer: shareWith: {from: "Selector", namespaceLabels: "kagent.dev/tools": "shared"}
	expect: components: {
		kagent: properties: values: "kagent-tools": remoteMCPServer: allowedNamespaces: {
			from: "Selector"
			selector: matchLabels: "kagent.dev/tools": "shared"
		}
		"kagent-shared-tool-server"?: _|_
	}
}

"line 1.x maps the default model, Mistral among them": test.#AddonRender & _one & {
	parameter: defaultModel: {provider: "Mistral", model: "mistral-small-latest", secret: {name: "mistral", key: "KEY"}}
	expect: components: kagent: properties: values: providers: {
		default: "mistral"
		mistral: {model: "mistral-small-latest", apiKeySecretRef: "mistral", apiKeySecretKey: "KEY"}
	}
}

"line 1.x maps Ollama's host": test.#AddonRender & _one & {
	parameter: defaultModel: {provider: "Ollama", ollamaHost: "http://host.k3d.internal:11434"}
	expect: components: kagent: properties: values: providers: {default: "ollama", ollama: config: host: "http://host.k3d.internal:11434"}
}

"line 1.x maps the Pods section, replicas and availability onto the controller, UI and tool server": test.#AddonRender & _one & {
	parameter: {
		replicas:         2
		highAvailability: true
		monitoring:       true
		resources: limits: memory: "1Gi"
		nodeSelector: pool: "system"
		imageRegistry: "registry.example.com"
		imagePullSecrets: ["pull"]
	}
	expect: components: kagent: properties: values: {
		controller: {replicas: 2, pdb: enabled: true, metrics: enabled: true, resources: limits: memory: "1Gi", nodeSelector: pool: "system"}
		ui: {replicas: 2, pdb: enabled: true, resources: limits: memory: "1Gi", nodeSelector: pool: "system"}
		"kagent-tools": {replicaCount: 2, nodeSelector: pool: "system"}
		global: {imageRegistry: "registry.example.com", imagePullSecrets: [{name: "pull"}]}
	}
}

"line 1.x sends traces to the endpoint named": test.#AddonRender & _one & {
	parameter: tracing: endpoint: "http://otel-collector.observability:4318"
	expect: components: kagent: properties: values: config: telemetry: traces: endpoint: "http://otel-collector.observability:4318"
}

"line 1.x watches the namespaces named, and kagent's own": test.#AddonRender & _one & {
	parameter: watchNamespaces: ["team-a"]
	expect: components: kagent: properties: values: rbac: namespaces: ["kagent", "team-a"]
}

"line 1.x lets values win over a parameter": test.#AddonRender & _one & {
	parameter: values: kagent: substrateWorkerPool: replicas: 5
	expect: components: kagent: properties: values: substrateWorkerPool: replicas: 5
}

"line 1.x takes a version of its own line": test.#AddonRender & _one & {
	parameter: version: "1.0.1"
	expect: components: kagent: properties: chart: version: "1.0.1"
}

// Refusals

"refuses a 1.x version on line 0.10, naming the switch": test.#AddonRender & {
	addon: ".."
	parameter: version: "1.0.2"
	expect: error:      =~"version 1.0.2 is kagent 1.x: set line=1.x, or give a 0.10 version"
}

"refuses a 0.10 version on line 1.x": test.#AddonRender & _one & {
	parameter: version: "0.10.7"
	expect: error:      =~"version 0.10.7 is kagent 0.10: set line=0.10, or give a 1.x version"
}

"refuses another namespace on line 1.x": test.#AddonRender & _one & {
	parameter: namespace: "agents"
	expect: error:        =~"line 1.x installs kagent into the kagent namespace"
}

"refuses Mistral on line 0.10": test.#AddonRender & {
	addon: ".."
	parameter: defaultModel: {provider: "Mistral", secret: {name: "m", key: "k"}}
	expect: error: =~"defaultModel.provider Mistral needs line 1.x"
}

"refuses an auth mode on line 1.x the addon has no design for": test.#AddonRender & _one & {
	parameter: values: kagent: config: server: auth: mode: "jwt"
	expect: error: =~"values.kagent.config.server.auth.mode jwt"
}

"refuses a plain API key on line 1.x": test.#AddonRender & _one & {
	parameter: values: kagent: providers: anthropic: apiKey: "sk-secret"
	expect: error: =~"values.kagent.providers.anthropic.apiKey holds a credential in plain text"
}

"refuses the tool server's Prometheus password on line 1.x": test.#AddonRender & _one & {
	parameter: values: kagent: "kagent-tools": tools: prometheus: password: "pw"
	expect: error: =~"values.kagent.kagent-tools.tools.prometheus.password holds a credential in plain text"
}

"refuses harnesses on line 1.x with no snapshot location": test.#AddonRender & _one & {
	parameter: snapshotLocation: ""
	expect: error:               =~"snapshotLocation"
}

"refuses a switch from 0.10 to 1.x in place, naming the cutover": test.#AddonRender & _one & {
	previousVersion: "1.0.0"
	previousParameters: {}
	expect: error: =~"line 1.x replaces kagent 0.10, whose agents and database do not carry over: disable the addon first"
}

"refuses a switch from 1.x back to 0.10 in place": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: line: "1.x"
	expect: error:            =~"line 0.10 replaces kagent 1.x"
}

"an upgrade on 0.10 with the stored parameters is no switch": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: {version: "0.10.7", defaultModel: provider: "Ollama"}
	parameter: {version: "0.10.7", defaultModel: provider: "Ollama"}
	expect: components: kagent: properties: chart: version: "0.10.7"
}

"an upgrade on 1.x keeps the line": test.#AddonRender & _one & {
	previousVersion: "2.0.0"
	previousParameters: line: "1.x"
	expect: components: kagent: properties: chart: version: "1.0.2"
}

"Flux on line 1.x waits for the namespace": test.#AddonRender & _one & {
	parameter: installWith: "flux"
	expect: components: kagent: {
		dependsOn: ["kagent-namespace"]
		properties: objects: [{kind: "HelmRepository"}, {kind: "HelmRelease", spec: chart: spec: version: "1.0.2"}, {kind: "HelmRelease"}]
	}
}
