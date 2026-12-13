import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's trait, which Applications name as
// openbao/v1alpha1/agent-inject.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-openbao"
	spec: components: [{
		properties: objects: [{
			kind: "TraitDefinition"
			metadata: name: "openbao-v1alpha1-agent-inject"
			spec: {crate: "openbao", apiVersion: "v1alpha1"}
		}] @contains()
	}]
}]

// No component installs the chart.
_noChart: spec: components: [{type: "helmchart"}] @contains() @not()

// The config a fresh server starts with by default, whole. The apps policy may read the secret mount's settings, which
// External Secrets checks before it reads a secret: one server on pebbledb, unsealed by the key file, with an
// audit log, and set up at first start. Every {{ is written {{"{{"}}, since the chart runs the config through Helm's tpl.
_defaultConfig: """
	ui = true

	listener "tcp" {
	  address = "[::]:8200"
	  cluster_address = "[::]:8201"
	  tls_disable = 1
	}

	storage "pebbledb" {
	  path = "/openbao/data/pebbledb"
	}

	seal "static" {
	  current_key_id = "1"
	  current_key = "file:///openbao/userconfig/openbao-unseal/key"
	}

	audit "file" "stdout" {
	  description = "Audit log to the server's output"
	  options {
	    file_path = "stdout"
	  }
	}

	initialize "kubernetes" {
	  request "enable" {
	    operation = "update"
	    path = "sys/auth/kubernetes"
	    data = {
	      type = "kubernetes"
	    }
	  }
	  request "config" {
	    operation = "update"
	    path = "auth/kubernetes/config"
	    data = {
	      kubernetes_host = "https://kubernetes.default.svc"
	    }
	  }
	  request "read" {
	    operation = "read"
	    path = "sys/auth/kubernetes"
	  }
	}

	initialize "secrets" {
	  request "kv" {
	    operation = "update"
	    path = "sys/mounts/secret"
	    data = {
	      type = "kv"
	      options = {
	        version = "2"
	      }
	    }
	  }
	}

	initialize "policies" {
	  request "apps" {
	    operation = "update"
	    path = "sys/policies/acl/apps"
	    data = {
	      policy = {
	        eval_source = "cel"
	        eval_type = "string"
	        expression = "'path \\"secret/data/apps/{{"{{"}}identity.entity.aliases.' + responses.kubernetes.read.data.accessor + '.metadata.service_account_namespace}}/*\\" {\\\\n  capabilities = [\\"read\\"]\\\\n}\\\\npath \\"secret/metadata/apps/{{"{{"}}identity.entity.aliases.' + responses.kubernetes.read.data.accessor + '.metadata.service_account_namespace}}/*\\" {\\\\n  capabilities = [\\"read\\", \\"list\\"]\\\\n}\\\\npath \\"sys/mounts/secret\\" {\\\\n  capabilities = [\\"read\\"]\\\\n}\\\\n'"
	      }
	    }
	  }
	  request "admin" {
	    operation = "update"
	    path = "sys/policies/acl/admin"
	    data = {
	      policy = "path \\"*\\" {\\n  capabilities = [\\"create\\", \\"read\\", \\"update\\", \\"patch\\", \\"delete\\", \\"list\\", \\"sudo\\"]\\n}\\n"
	    }
	  }
	}

	initialize "roles" {
	  request "apps" {
	    operation = "update"
	    path = "auth/kubernetes/role/apps"
	    data = {
	      bound_service_account_names = ["*"]
	      bound_service_account_namespaces = ["*"]
	      token_policies = ["apps"]
	      token_ttl = "1h"
	    }
	  }
	  request "admin" {
	    operation = "update"
	    path = "auth/kubernetes/role/admin"
	    data = {
	      bound_service_account_names = ["openbao-admin"]
	      bound_service_account_namespaces = ["openbao"]
	      token_policies = ["admin"]
	      token_ttl = "1h"
	    }
	  }
	}

	"""

// The copy Job of the unseal key, kept when the addon goes, generating one when none was made.
_copyJob: {
	name: =~"^openbao-admin-copy-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["openbao-admin-copy-access"] @exact()
	properties: {
		cmd: [_, _, =~#""addons\.oam\.dev/keep":"true""# & !~"ownerReferences"]
		env: [
			{name: "HOME", value: "/tmp"},
			{name: "SECRET", value: "openbao-unseal"},
			{name: "NAMESPACE", value: "openbao"},
			{name: "ROLE", value: "openbao-admin-copy"},
			{name: "KEYS", value: "key"},
			{name: "OUT", value: "/generated"},
		] @exact()
	}
	traits: [_, {properties: operations: [_, _, _, _, _, {
		path: "/spec/template/spec/initContainers"
		value: [{command: [_, _, =~#"head -c 32 /dev/urandom \| od -An -tx1 \| tr -d ' \\n' >"\$OUT/key""#]}]
	}]}]
}

"installs OpenBao 0.30.8 into openbao on the hub: one server on pebbledb, unsealed by a key it never sees, set up at first start": test.#AddonRender & {
	addon: ".."
	expect: {
		components: openbao: {
			type: "helmchart"
			properties: {
				chart: {source: "openbao", repoURL: "https://openbao.github.io/openbao-helm", version: "0.30.8"}
				release: {name: "openbao", namespace: "openbao"}
				values: {
					fullnameOverride: "openbao"
					global: {tlsDisable: true, externalBaoAddr?: _|_, imagePullSecrets?: _|_}
					server: {
						enabled:            true
						logLevel:           "info"
						updateStrategyType: "RollingUpdate"
						dataStorage: {size: "10Gi", storageClass?: _|_}
						standalone: {enabled: true, config: _defaultConfig}
						ha: enabled: false
						extraVolumes: [{type: "secret", name: "openbao-unseal"}] @exact()
						image?:             _|_
						resources?:         _|_
						affinity?:          _|_
						gateway?:           _|_
					}
					injector: {
						enabled:             true
						replicas:            1
						logLevel:            "info"
						agentImage?:         _|_
						podDisruptionBudget?: _|_
					}
					ui: enabled: true
					serverTelemetry: {serviceMonitor: enabled: false, prometheusRules: enabled: false}
					csi: enabled:           false
					snapshotAgent: enabled: false
					extraObjects: [
						{kind: "Role", metadata: name: "openbao-admin-copy"},
						{kind: "RoleBinding", metadata: name: "openbao-admin-copy"},
						{apiVersion: "v1", kind: "ServiceAccount", metadata: name: "openbao-admin"},
					] @exact()
				}
			}
		}
		components: "crate-openbao": _crateDefs
		components: "openbao-admin-copy-access": properties: objects: [
			{kind: "ServiceAccount", metadata: {name: "openbao-admin-copy", namespace: "vela-system"}},
			{kind: "Role", rules: [{resourceNames: ["openbao-unseal"], verbs: ["get"]}] @exact()},
			{kind: "RoleBinding"},
		] @exact()
		application: spec: {
			components: [_copyJob] @contains()
			policies: [
				{type: "topology", name: "deploy-openbao", properties: {clusters: ["local"]} @exact()},
				{name: "openbao-admin-copy-clean-up", type: "garbage-collect"},
			] @contains()
		}
		plan: scenarios: {flux: false, argo: false, "external-secrets": false}
	}
}

"names no CRD, so the owners check lists none": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{name: "install-owners", properties: crdNames: [] @exact()}] @contains()
}

"no key, token or password in anything the addon applies": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [{
		properties: values?: server: standalone: config: !~"[0-9a-f]{64}|current_key = \"[^f]|root"
	}] @contains()
	expect: components: openbao: properties: values: server: standalone: config: !~"token = |password"
}

"refuses a chart older than 0.30.0, which runs OpenBao 2.6 and earlier": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.29.4"
	expect: error: =~"version 0\\.29\\.4 is older than 0\\.30\\.0"
}

"a range within 0.30": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.30.8"
	expect: components: openbao: properties: chart: version: "~0.30.8"
}

"refuses a range across 0.x minors": test.#AddonRender & {
	addon: ".."
	parameter: version: ">=0.30.0 <0.32.0"
	expect: error: =~"spans more than one 0\\.x minor"
}

"namespace moves the server, its copy of the key and the admin's sign-in": test.#AddonRender & {
	addon: ".."
	parameter: namespace: "secrets"
	expect: components: openbao: properties: {
		release: namespace: "secrets"
		values: server: standalone: config: =~#"bound_service_account_namespaces = \["secrets"\]"#
	}
	expect: application: spec: components: [{
		name: =~"^openbao-admin-copy-"
		properties: env: [_, _, {name: "NAMESPACE", value: "secrets"}, _, _, _]
	}] @contains()
}

"shamir: no seal, no setup, no key copy, no admin account": test.#AddonRender & {
	addon: ".."
	parameter: unseal: "shamir"
	expect: components: {
		openbao: properties: values: {
			server: {
				standalone: config: !~"seal|initialize"
				extraVolumes?: _|_
			}
			extraObjects?: _|_
		}
		"openbao-admin-copy-access"?: _|_
	}
	expect: application: spec: components: [{type: "task"}] @contains() @not()
}

"the audit log can be turned off": test.#AddonRender & {
	addon: ".."
	parameter: audit: false
	expect: components: openbao: properties: values: server: standalone: config: !~"audit"
}

"unsealSecret and unsealKeyId name another key": test.#AddonRender & {
	addon: ".."
	parameter: {unsealSecret: "bao-key", unsealKeyId: "2026-12"}
	expect: components: openbao: properties: values: server: {
		standalone: config: =~#"seal "static" \{\n  current_key_id = "2026-12"\n  current_key = "file:///openbao/userconfig/bao-key/key"\n\}"#
		extraVolumes: [{type: "secret", name: "bao-key"}]
	}
	expect: components: "openbao-admin-copy-access": properties: objects: [_, {rules: [{resourceNames: ["bao-key"]}]}, _]
}

"server false runs the injector alone against an external address": test.#AddonRender & {
	addon: ".."
	parameter: {server: false, externalAddress: "https://vault.example.com:8200"}
	expect: components: {
		openbao: properties: values: {
			global: externalBaoAddr: "https://vault.example.com:8200"
			server: {
				enabled:     false
				standalone?: _|_
				ha?:         _|_
			}
			injector: enabled: true
			extraObjects?: _|_
		}
		"openbao-admin-copy-access"?: _|_
	}
}

"refuses server false without an external address": test.#AddonRender & {
	addon: ".."
	parameter: server: false
	expect: error: =~"externalAddress"
}

"refuses an external address beside its own server": test.#AddonRender & {
	addon: ".."
	parameter: externalAddress: "https://vault.example.com:8200"
	expect: error: =~"externalAddress is for server false"
}

"highAvailability: three raft peers that join each other, OnDelete, two injectors, disruption budgets": test.#AddonRender & {
	addon: ".."
	parameter: {highAvailability: true, replicas: 3}
	expect: components: openbao: properties: values: {
		server: {
			updateStrategyType: "OnDelete"
			standalone: enabled: false
			ha: {
				enabled:  true
				replicas: 3
				raft: {
					enabled:   true
					setNodeId: true
					config:    =~#"storage "raft" \{\n  path = "/openbao/data"\n  retry_join \{\n    leader_api_addr = "http://openbao-0.openbao-internal:8200"\n  \}\n  retry_join \{\n    leader_api_addr = "http://openbao-1.openbao-internal:8200"\n  \}\n  retry_join \{\n    leader_api_addr = "http://openbao-2.openbao-internal:8200"\n  \}\n\}\n\nservice_registration "kubernetes" \{\}\n"#
				}
			}
		}
		injector: {replicas: 2, podDisruptionBudget: maxUnavailable: 1}
	}
}

"highAvailability's config has no pebbledb": test.#AddonRender & {
	addon: ".."
	parameter: {highAvailability: true, replicas: 5}
	expect: components: openbao: properties: values: server: ha: raft: config: !~"pebbledb" & =~"openbao-4\\.openbao-internal"
}

"refuses highAvailability under three servers": test.#AddonRender & {
	addon: ".."
	parameter: {highAvailability: true, replicas: 2}
	expect: error: =~"highAvailability needs replicas 3 or more"
}

"refuses more than one server without highAvailability": test.#AddonRender & {
	addon: ".."
	parameter: replicas: 2
	expect: error: =~"replicas 2 needs highAvailability"
}

"storage sizes the claim and picks its class": test.#AddonRender & {
	addon: ".."
	parameter: storage: {size: "50Gi", storageClass: "fast"}
	expect: components: openbao: properties: values: server: dataStorage: {size: "50Gi", storageClass: "fast"}
}

"injector false": test.#AddonRender & {
	addon: ".."
	parameter: injector: false
	expect: components: openbao: properties: values: injector: enabled: false
}

"agentImage swaps the agent the injector adds": test.#AddonRender & {
	addon: ".."
	parameter: agentImage: {registry: "docker.io", repository: "hashicorp/vault", tag: "1.21.0"}
	expect: components: openbao: properties: values: injector: agentImage: {registry: "docker.io", repository: "hashicorp/vault", tag: "1.21.0"} @exact()
}

"ui false": test.#AddonRender & {
	addon: ".."
	parameter: ui: false
	expect: components: openbao: properties: values: {
		ui: enabled: false
		server: standalone: config: =~"^ui = false\n"
	}
}

"gateway: the chart's HTTPRoute for the host, on the Gateway named": test.#AddonRender & {
	addon: ".."
	parameter: gateway: {host: "openbao.example.com", parentRef: {name: "eg", namespace: "envoy-gateway-system"}}
	expect: components: openbao: properties: values: server: gateway: httpRoute: {
		enabled: true
		hosts: ["openbao.example.com"] @exact()
		parentRefs: [{name: "eg", namespace: "envoy-gateway-system", sectionName?: _|_}] @exact()
	}
}

"monitoring: ServiceMonitor, rules, and metrics open without a token": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: openbao: properties: values: {
		serverTelemetry: {serviceMonitor: enabled: true, prometheusRules: enabled: true}
		server: standalone: config: =~#"tls_disable = 1\n  telemetry \{\n    unauthenticated_metrics_access = true\n  \}\n\}"# & =~#"\ntelemetry \{\n  prometheus_retention_time = "30s"\n  disable_hostname = true\n\}\n"#
	}
}

"logLevel reaches the server and the injector": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "debug"
	expect: components: openbao: properties: values: {server: logLevel: "debug", injector: logLevel: "debug"}
}

"pod settings reach the server and the injector, resources the server alone": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: requests: {cpu: "250m", memory: "256Mi"}
		nodeSelector: pool: "secrets"
		tolerations: [{key: "dedicated", value: "secrets", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "pool", operator: "In", values: ["secrets"]}]}]
		priorityClassName: "system-cluster-critical"
	}
	expect: components: openbao: properties: values: {
		server: {
			resources: requests: {cpu: "250m", memory: "256Mi"}
			nodeSelector: pool: "secrets"
			tolerations: [{key: "dedicated", operator: "Equal", value: "secrets", effect: "NoSchedule"}]
			affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [_]
			priorityClassName: "system-cluster-critical"
		}
		injector: {
			resources?: _|_
			nodeSelector: pool: "secrets"
			tolerations: [_]
			affinity: nodeAffinity: _
			priorityClassName: "system-cluster-critical"
		}
	}
}

"an empty affinity drops the chart's one node per pod": test.#AddonRender & {
	addon: ".."
	parameter: affinity: {}
	expect: components: openbao: properties: values: {server: affinity: {} @exact(), injector: affinity: {} @exact()}
}

"imageRegistry reaches every image, imagePullSecrets every pod": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["pull"]}
	expect: components: openbao: properties: values: {
		global: imagePullSecrets: [{name: "pull"}] @exact()
		server: image: registry:   "registry.example.com"
		injector: image: registry: "registry.example.com"
		injector: agentImage: registry: "registry.example.com"
	}
}

"values win over a parameter's mapping, the config included": test.#AddonRender & {
	addon: ".."
	parameter: values: {server: {logLevel: "trace", standalone: config: "ui = true\n"}, injector: replicas: 3}
	expect: components: openbao: properties: values: {
		server: {logLevel: "trace", standalone: config: "ui = true\n"}
		injector: replicas: 3
	}
}

"external-secrets keeps the unseal key from the store, in with the chart, with no copy Job": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", secretStore: name: "platform", unsealKey: {key: "openbao/unseal", property: "key"}}
	expect: {
		components: openbao: properties: values: extraObjects: [{
			kind: "ExternalSecret"
			metadata: {name: "openbao-unseal", namespace: "openbao"}
			spec: data: [{secretKey: "key", remoteRef: {key: "openbao/unseal", property: "key"}}] @exact()
		}, {kind: "ServiceAccount", metadata: name: "openbao-admin"}] @exact()
		components: "openbao-admin-copy-access"?: _|_
		plan: {
			scenarios: "external-secrets": true
			dependencies: [{name: "external-secrets", version: ">=1.0.0"}] @contains()
		}
	}
}

"refuses external-secrets with no static key to keep": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", secretStore: name: "platform", unsealKey: key: "openbao/unseal", unseal: "shamir"}
	expect: error: =~"secretSource external-secrets keeps the static unseal key"
}

"flux: a HelmRelease, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: openbao: {
			type: "k8s-objects"
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://openbao.github.io/openbao-helm"
			}, {
				kind: "HelmRelease"
				spec: {
					releaseName:     "openbao"
					targetNamespace: "openbao"
					chart: spec: {chart: "openbao", version: "0.30.8"}
					values: server: standalone: config: _defaultConfig
				}
			}] @exact()
		}
		application: spec: components: [_copyJob] @contains()
		application: spec: workflow: steps: [{name: "install-ready", properties: installWith: "flux"}] @contains()
		plan: {
			scenarios: flux: true
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"argo: an Argo CD Application, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: openbao: properties: objects: [{
			kind: "Application"
			spec: {
				source: {repoURL: "https://openbao.github.io/openbao-helm", chart: "openbao", targetRevision: "0.30.8", helm: values: =~"fullnameOverride: openbao"}
				destination: namespace: "openbao"
			}
		}] @exact()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the trait alone, for an injector run another way": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		application: _noChart
		components: "crate-openbao": _crateDefs
		components: openbao?:                     _|_
		components: "openbao-admin-copy-access"?: _|_
	}
}

"named clusters, each with a server of its own": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "spoke"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-openbao", properties: clusters: ["local", "spoke"]}] @contains()
}

"refuses a change of unseal on a running server": test.#AddonRender & {
	addon: ".."
	previousVersion: "1.0.0"
	previousParameters: unseal: "static"
	parameter: unseal: "shamir"
	expect: error: =~"unseal can't change from static to shamir"
}

"the same unseal on an upgrade goes through": test.#AddonRender & {
	addon: ".."
	previousVersion: "1.0.0"
	previousParameters: unseal: "static"
	expect: components: openbao: type: "helmchart"
}

"refuses shamir on a server enabled with the default static seal, which the recorded parameters leave out": test.#AddonRender & {
	addon: ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.30.8"
	parameter: unseal: "shamir"
	expect: error: =~"unseal can't change from static to shamir"
}

"the injector rolls one pod at a time with no surge, which the chart's one pod per node would leave Pending": test.#AddonRender & {
	addon: ".."
	expect: components: openbao: properties: values: injector: strategy: {type: "RollingUpdate", rollingUpdate: {maxSurge: 0, maxUnavailable: 1}} @exact()
}
