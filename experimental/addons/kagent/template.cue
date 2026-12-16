package main

import (
	"list"
	"regexp"
	"strconv"
)

// The chart's built-in agents, each a subchart <name>-agent.
_builtinAgents: ["k8s", "kgateway", "istio", "promql", "observability", "argo-rollouts", "helm", "cilium-policy", "cilium-manager", "cilium-debug"]

// The chart's key under providers for each defaultModel.provider.
_providerKeys: {OpenAI: "openAI", Anthropic: "anthropic", AzureOpenAI: "azureOpenAI", Gemini: "gemini", Ollama: "ollama", Mistral: "mistral"}

_model:    parameter.defaultModel
_provider: _providerKeys[_model.provider]
_tools:    parameter.toolServer

// The line picks the chart's major and the crate line: 0.10 by default, kagent 1.x on Agent Substrate.
_one: parameter.line == "1.x"
_version: [if parameter.version != _|_ {parameter.version}, if _one {"1.0.2"}, "0.10.7"][0]
// The version's major, its first number, read from the parameter as a scenario's when does.
_versionMajor: [if _version =~ "^[^0-9]*[0-9]+" {strconv.Atoi(regexp.FindSubmatch("^[^0-9]*([0-9]+)", _version)[1])}, -1][0]

// An upgrade that changes the line: kagent 0.10 and 1.x share no API group, database or runtime, so moving between
// them is a cutover, never an in-place upgrade. Definitions alone carry nothing to lose.
_previous: [if context.addon.previousParameters != _|_ {context.addon.previousParameters}, {}][0]
_previousLine: [if _previous.line != _|_ {_previous.line}, "0.10"][0]
_previousCharts: [if _previous.chartInstall != _|_ {_previous.chartInstall}, true][0]
_switched: context.addon.previousParameters != _|_ && _previousLine != parameter.line && _previousCharts && parameter.chartInstall

_lineProblems: [
	if !_one && _versionMajor > 0 {"version \(_version) is kagent 1.x: set line=1.x, or give a 0.10 version"},
	if _one && _versionMajor == 0 {"version \(_version) is kagent 0.10: set line=0.10, or give a 1.x version"},
	if _switched {
		"line \(parameter.line) replaces kagent \(_previousLine), whose agents and database do not carry over: disable the addon first (vela addon disable kagent; keepCRDs leaves the old CRDs and their objects), then enable it with line=\(parameter.line), as the addon's upgrading guide shows"
	},
]
if len(_lineProblems) > 0 {
	_refuseLine: "\(_lineProblems[0])": true & false
}

// The user's values for the kagent chart, read for the credentials refused below.
_userValues: [if parameter.values != _|_ if parameter.values.kagent != _|_ {parameter.values.kagent}, {}][0]
_userProviders: [if _userValues.providers != _|_ {_userValues.providers}, {}][0]

// Chart values that take a credential as plain text, which would sit in the addon's Application and the Helm release.
_plainCredentials: [
	for k, p in _userProviders if (p & {...}) != _|_ if p.apiKey != _|_ {
		path: "providers.\(k).apiKey"
		fix:  "create a Secret and name it in defaultModel.secret"
	},
	if _userProviders.azureOpenAI.config.azureAdToken != _|_ if _userProviders.azureOpenAI.config.azureAdToken != "" {
		path: "providers.azureOpenAI.config.azureAdToken"
		fix:  "give an API key in a Secret instead, named in defaultModel.secret"
	},
	if _userValues.database.postgres.url != _|_ if _userValues.database.postgres.url != "" {
		path: "database.postgres.url"
		fix:  "put the URL in a Secret and name it in database.external"
	},
	if _userValues["grafana-mcp"].grafana.serviceAccountToken != _|_ if _userValues["grafana-mcp"].grafana.serviceAccountToken != "" {
		path: "grafana-mcp.grafana.serviceAccountToken"
		fix:  "leave it unset"
	},
	for f in ["clientSecret", "cookieSecret"] if _userValues["oauth2-proxy"].config[f] != _|_ if _userValues["oauth2-proxy"].config[f] != "" {
		path: "oauth2-proxy.config.\(f)"
		fix:  "put it in a Secret and name the Secret in oauth2-proxy.config.existingSecret"
	},
	if _userValues["kagent-tools"].tools.prometheus.password != _|_ if _userValues["kagent-tools"].tools.prometheus.password != "" {
		path: "kagent-tools.tools.prometheus.password"
		fix:  "leave it unset"
	},
	if _userValues["kagent-tools"].tools.grafana.apiKey != _|_ if _userValues["kagent-tools"].tools.grafana.apiKey != "" {
		path: "kagent-tools.tools.grafana.apiKey"
		fix:  "leave it unset"
	},
]

// Problems with the parameters on either line.
_commonProblems: [
	for c in _plainCredentials {"values.kagent.\(c.path) holds a credential in plain text, which would sit in the addon's Application and Helm release: \(c.fix)"},
	if parameter.highAvailability && parameter.replicas < 2 {
		"highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain"
	},
	if _tools.readSecrets && _tools.access != "read" {
		"toolServer.readSecrets applies to read access: admin reads every Secret already, and off runs no tool server"
	},
	if _tools.shareWith != _|_ && _tools.access == "off" {
		"toolServer.shareWith shares the built-in tool server, and toolServer.access is off"
	},
	if _tools.shareWith != _|_ && !parameter.chartInstall {
		"toolServer.shareWith shares the tool server the chart installs, and chartInstall is false"
	},
	if _tools.shareWith != _|_ if _tools.shareWith.from == "Selector" && _tools.shareWith.namespaceLabels == _|_ {
		"toolServer.shareWith from Selector needs namespaceLabels, the labels a namespace must carry"
	},
	if _tools.shareWith != _|_ if _tools.shareWith.from == "All" && _tools.shareWith.namespaceLabels != _|_ {
		"toolServer.shareWith from All shares with every namespace: drop namespaceLabels"
	},
	if _model.provider == "AzureOpenAI" && _model.azure == _|_ {
		"defaultModel.provider AzureOpenAI needs defaultModel.azure.endpoint"
	},
	if _model.provider != "AzureOpenAI" && _model.azure != _|_ {
		"defaultModel.azure applies to provider AzureOpenAI, and the provider is \(_model.provider)"
	},
	if _model.provider != "Ollama" && _model.ollamaHost != _|_ {
		"defaultModel.ollamaHost applies to provider Ollama, and the provider is \(_model.provider)"
	},
	if _model.provider == "Ollama" && _model.secret != _|_ {
		"defaultModel.secret: Ollama takes no API key"
	},
]

// Each line sets the chart's values and its own problems.
_values: {...}
_problems: [...string]
_namespace: {...}

if !_one {
	// builtinAgents is optional: a list's default doesn't reach the parameter schema, and VelaUX's form requires any field the schema lists as required.
	_agents: [if parameter.builtinAgents != _|_ {parameter.builtinAgents}, []][0]
	_db: parameter.database

	_problems: [
		for p in _commonProblems {p},
		if parameter.memory && _db.external == _|_ {
			"memory needs database.external: agent memory needs the pgvector extension, which the bundled PostgreSQL has not"
		},
		if _tools.access == "off" && len(_agents) > 0 {
			"toolServer.access off removes the tool server the built-in agents use: turn them off, or keep the tool server"
		},
		if _model.provider == "Mistral" {
			"defaultModel.provider Mistral needs line 1.x: kagent 0.10 has no Mistral provider"
		},
	]

	// Each parameter becomes a default, so the same key in parameter.values.kagent wins.
	_values: {
		providers: {
			default: *_provider | _
			if _model.model != _|_ {
				(_provider): model: *_model.model | _
			}
			if _model.secret != _|_ {
				(_provider): {
					apiKeySecretRef: *_model.secret.name | _
					apiKeySecretKey: *_model.secret.key | _
				}
			}
			if _model.ollamaHost != _|_ {
				ollama: config: host: *_model.ollamaHost | _
			}
			if _model.azure != _|_ {
				azureOpenAI: config: {
					azureEndpoint: *_model.azure.endpoint | _
					if _model.azure.deployment != _|_ {azureDeployment: *_model.azure.deployment | _}
					if _model.azure.apiVersion != _|_ {apiVersion: *_model.azure.apiVersion | _}
				}
			}
		}

		// Upstream runs every built-in agent; the addon runs those named.
		for a in _builtinAgents {
			"\(a)-agent": enabled: *list.Contains(_agents, a) | _
		}
		"grafana-mcp": enabled: *list.Contains(_agents, "observability") | _

		"kagent-tools": {
			replicaCount: *parameter.replicas | _
			// Upstream's default is admin: a ClusterRole of every verb on every resource, and the shell tool.
			if _tools.access == "read" {
				rbac: readOnly: *true | _
				tools: args: *["--read-only"] | _
			}
			if _tools.access == "off" {
				enabled: *false | _
			}
			if _tools.groups != _|_ {
				tools: enabledTools: *_tools.groups | _
			}
			if _tools.readSecrets {
				rbac: allowSecrets: *true | _
			}
			if parameter.highAvailability {
				podDisruptionBudget: enabled: *true | _
			}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.imageRegistry != _|_ {
				tools: image: registry: *parameter.imageRegistry | _
			}
		}

		kmcp: {
			controller: replicaCount: *parameter.replicas | _
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.imageRegistry != _|_ {
				image: repository: *"\(parameter.imageRegistry)/kagent-dev/kmcp/controller" | _
			}
			if parameter.imagePullSecrets != _|_ {
				imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
			}
		}

		controller: {
			replicas: *parameter.replicas | _
			if parameter.highAvailability {pdb: enabled: *true | _}
			if parameter.monitoring {metrics: enabled: *true | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}

			// The URL is read from the Secret's file, so it never passes through values.
			if _db.external != _|_ {
				volumes: *[{name: "kagent-database", secret: secretName: _db.external.secretName}] | _
				volumeMounts: *[{name: "kagent-database", mountPath: "/etc/kagent/database", readOnly: true}] | _
			}
		}

		ui: {
			replicas: *parameter.replicas | _
			if parameter.highAvailability {pdb: enabled: *true | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		}

		database: postgres: {
			if _db.external != _|_ {
				bundled: enabled: *false | _
				urlFile: *"/etc/kagent/database/\(_db.external.key)" | _
			}
			if _db.external == _|_ {
				bundled: {
					storage: *_db.storage | _
					if _db.storageClassName != _|_ {storageClassName: *_db.storageClassName | _}
					if parameter.imageRegistry != _|_ {image: registry: *parameter.imageRegistry | _}
				}
			}
			if parameter.memory {vectorEnabled: *true | _}
		}

		if parameter.watchNamespaces != _|_ {
			// The chart refuses namespaced RBAC that leaves out its own namespace.
			rbac: namespaces: *[parameter.namespace, for n in parameter.watchNamespaces if n != parameter.namespace {n}] | _
		}
		if parameter.tracing != _|_ {
			otel: tracing: {
				enabled: *true | _
				exporter: otlp: endpoint: *parameter.tracing.endpoint | _
			}
		}
		if parameter.imageRegistry != _|_ {
			registry: *parameter.imageRegistry | _
		}
		if parameter.imagePullSecrets != _|_ {
			// The controller and UI read imagePullSecrets, the bundled PostgreSQL and the tool server global's.
			imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
			global: imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
		}
	}
}

if _one {
	_ext:     _database.roles
	_workers: parameter.workers
	// harnesses is optional, as builtinAgents is on 0.10: a list's default doesn't reach the parameter schema.
	_harnesses: [if parameter.harnesses != _|_ {parameter.harnesses}, ["kagent"]][0]
	// The worker image of the Substrate the agent-substrate addon installs, for the class.
	_workerImage: [if _workers.image != _|_ {_workers.image}, "ghcr.io/kagent-dev/substrate/ateworker-\(_workers.class):v1.0.1"][0]
	_userAuth: [if _userValues.config.server.auth.mode != _|_ {_userValues.config.server.auth.mode}, "insecure"][0]

	_problems: [
		for p in _commonProblems {p},
		// agent-substrate's default clients let kagent/kagent-controller call its API and reach actors.
		if parameter.namespace != "kagent" {
			"line 1.x installs kagent into the kagent namespace, the one the agent-substrate addon lets call its API: leave namespace unset"
		},
		if _userAuth != "insecure" {
			"values.kagent.config.server.auth.mode \(_userAuth) needs an identity provider the addon does not set up yet: leave it insecure and keep kagent's API inside the cluster, as the addon's guide says"
		},
		if parameter.database.provider == "cloudnative-pg" if parameter.database.external != _|_ {
			"database.external is for an external database: with provider cloudnative-pg, the addon makes the database and its Secrets; set provider external to bring your own"
		},
		if len(_harnesses) > 0 && parameter.snapshotLocation == "" {
			"harnesses need a snapshotLocation, the bucket path their agents snapshot to"
		},
	]

	// Each parameter becomes a default, so the same key in parameter.values.kagent wins.
	_values: {
		providers: {
			default: *_provider | _
			if _model.model != _|_ {
				(_provider): model: *_model.model | _
			}
			if _model.secret != _|_ {
				(_provider): {
					apiKeySecretRef: *_model.secret.name | _
					apiKeySecretKey: *_model.secret.key | _
				}
			}
			if _model.ollamaHost != _|_ {
				ollama: config: host: *_model.ollamaHost | _
			}
			if _model.azure != _|_ {
				azureOpenAI: config: {
					azureEndpoint: *_model.azure.endpoint | _
					if _model.azure.deployment != _|_ {azureDeployment: *_model.azure.deployment | _}
					if _model.azure.apiVersion != _|_ {apiVersion: *_model.azure.apiVersion | _}
				}
			}
		}

		"kagent-tools": {
			replicaCount: *parameter.replicas | _
			// Upstream's default is admin: a ClusterRole of every verb on every resource, and the shell tool.
			if _tools.access == "read" {
				rbac: readOnly: *true | _
				tools: args: *["--read-only"] | _
			}
			if _tools.access == "off" {
				enabled: *false | _
			}
			if _tools.groups != _|_ {
				tools: enabledTools: *_tools.groups | _
			}
			if _tools.readSecrets {
				rbac: allowSecrets: *true | _
			}

			// The chart's own RemoteMCPServer for the tool server takes the namespaces it is shared with.
			if _tools.shareWith != _|_ {
				remoteMCPServer: allowedNamespaces: {
					from: *_tools.shareWith.from | _
					if _tools.shareWith.namespaceLabels != _|_ {
						selector: matchLabels: *_tools.shareWith.namespaceLabels | _
					}
				}
			}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.imageRegistry != _|_ {
				tools: image: registry: *parameter.imageRegistry | _
			}
		}

		controller: {
			replicas: *parameter.replicas | _
			// The controller calls Substrate's API with its pod certificate, as kagent's own installer sets it up.
			substrateClientCertificate: enabled: *true | _
			if parameter.highAvailability {pdb: enabled: *true | _}
			if parameter.monitoring {metrics: enabled: *true | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		}

		ui: {
			replicas: *parameter.replicas | _
			if !parameter.ui {enabled: *false | _}
			if parameter.highAvailability {pdb: enabled: *true | _}
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
		}

		substrateWorkerPool: {
			create:       *true | _
			sandboxClass: *_workers.class | _
			replicas:     *_workers.replicas | _
			workerImage:  *_workerImage | _
			if _workers.resources != _|_ || _workers.nodeSelector != _|_ || _workers.tolerations != _|_ {
				template: {
					if _workers.resources != _|_ {resources: *_workers.resources | _}
					if _workers.nodeSelector != _|_ {nodeSelector: *_workers.nodeSelector | _}
					if _workers.tolerations != _|_ {tolerations: *_workers.tolerations | _}
				}
			}
		}

		harnesses: {
			enabled: *(len(_harnesses) > 0) | _
			if len(_harnesses) > 0 {
				snapshotLocation: *parameter.snapshotLocation | _
				for h in ["kagent", "claude", "codex"] {
					(h): enabled: *list.Contains(_harnesses, h) | _
				}
			}
		}

		config: {
			runtimeDefaults: {
				cpu:    *parameter.runtimeDefaults.cpu | _
				memory: *parameter.runtimeDefaults.memory | _
			}
			database: {
				owner: role:     *_ext.ownerRole | _
				readWrite: role: *_ext.readWriteRole | _
				schema: *_ext.schema | _
				if parameter.memory {vectorEnabled: *true | _}
			}
			if parameter.tracing != _|_ {
				telemetry: traces: endpoint: *parameter.tracing.endpoint | _
			}
		}

		// The connection strings stay in their Secrets: the chart reads them by reference.
		database: postgres: {
			ownerConnectionStringSecretRef: {name: *_database.owner.secret | _, key: *_database.owner.key | _}
			readWriteConnectionStringSecretRef: {name: *_database.readWrite.secret | _, key: *_database.readWrite.key | _}
			clientCertificate: enabled: *_ext.clientCertificate | _
		}

		if parameter.watchNamespaces != _|_ {
			// The chart refuses namespaced RBAC that leaves out its own namespace.
			rbac: namespaces: *[parameter.namespace, for n in parameter.watchNamespaces if n != parameter.namespace {n}] | _
		}
		if parameter.imageRegistry != _|_ || parameter.imagePullSecrets != _|_ {
			global: {
				if parameter.imageRegistry != _|_ {imageRegistry: *parameter.imageRegistry | _}
				if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
			}
		}
	}

	// kagent's namespace, labelled so Agent Substrate's network policy lets it call the API. It is never deleted: the
	// Secrets you made in it, the database's among them, stay when the addon goes.
	_namespace: {
		name: "kagent-namespace"
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "Namespace"
			metadata: {name: parameter.namespace, labels: "ate.dev/api-access": "true"}
		}]
	}
}

_databaseNames: [if _one for c in *_database.components | [] {c.name}]

_install: {
	name:      "kagent"
	namespace: parameter.namespace
	chart: {
		source:     "kagent"
		repoURL:    "oci://ghcr.io/kagent-dev/kagent/helm"
		version:    _version
		minVersion: "0.10.0"
		// 0.10 and 1.x, each with a crate line of its own; line picks which.
		majors: [0, 1]
	}
	keepCRDs: parameter.keepCRDs
	// kagent's CRDs come in a chart of their own, which must be installed first.
	charts: [{
		name: "kagent-crds"
		crds: true
	}, {
		name: "kagent"
		after: ["kagent-crds"]
		values: _values
	}]

	if _one && parameter.chartInstall {
		// Agent Substrate must be up before kagent 1.x starts: its controller makes atespaces on the API as it starts.
		deploySteps: [{
			name: "substrate-check"
			type: "kagent-substrate-check"
		},
			// The database comes up ahead of kagent, in its namespace, which it needs made first.
			if _database.components != _|_ {
				name: "namespace"
				type: "deploy"
				properties: policies: ["kagent-namespace-only", "deploy-kagent"]
			},
			if _database.components != _|_ {
				name: "database"
				type: "deploy"
				properties: policies: ["kagent-database", "deploy-kagent-database"]
			}, {
				name: "deploy"
				type: "deploy"
				properties: policies: ["kagent-components", "deploy-kagent"]
			}]
	}

	if len(_problems) > 0 {
		_refuseKagent: "\(_problems[0])": true & false
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			if _one && parameter.chartInstall {_namespace},
			// On 1.x the charts wait for kagent's namespace, labelled before kagent's first pod starts.
			for c in _install.components {
				c
				if _one if c.dependsOn == _|_ {dependsOn: ["kagent-namespace"]}
			},
			if !_one {_resourceTopology},
			if !_one if _tools.shareWith != _|_ {_sharedToolServer},
			if _one for c in *_database.components | [] {c},
		]
		// The hub alone unless clusters are named: each cluster needs its own model Secret.
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-kagent"
			properties: clusters: [if parameter.clusters != _|_ {parameter.clusters}, ["local"]][0]
		}, if _one && parameter.chartInstall {
			// The deploy step applies the addon's own components; KubeVela adds the crate's.
			name: "kagent-components"
			type: "override"
			properties: selector: [for c in components if !list.Contains(_databaseNames, c.name) {c.name}]
		}, if _one if _database.components != _|_ {
			name: "kagent-namespace-only"
			type: "override"
			properties: selector: ["kagent-namespace"]
		}, if _one && parameter.chartInstall {
			name: "kagent-namespace"
			type: "garbage-collect"
			properties: rules: [{selector: componentNames: ["kagent-namespace"], strategy: "never"}]
		}, if _one && parameter.chartInstall {
			// The namespace may be there already, made by hand or by an earlier install.
			name: "kagent-namespace-take-over"
			type: "take-over"
			properties: rules: [{selector: componentNames: ["kagent-namespace"]}]
		}, if _one for p in *_database.policies | [] {p}]
	}
}
