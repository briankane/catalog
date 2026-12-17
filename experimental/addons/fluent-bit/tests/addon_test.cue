import "vela/test"

// The thirteen Fluent Bit CRDs of the operator chart's crds/, by plural, which the CRDs Job applies from the operator's
// tag. Fluentd's aren't installed.
_crdPlurals: "clusterfilters clusterfluentbitconfigs clusterinputs clustermultilineparsers clusteroutputs clusterparsers collectors filters fluentbitconfigs fluentbits multilineparsers outputs parsers"

// The match every platform output takes with no namespaces: a record still tagged kube.*, or one a team's pipeline
// re-tagged under its namespace's hash.
_everyNamespace: #"^(?:[0-9a-f]{32}\.)?kube\."#

"installs the Fluent Operator 4.5.0, Fluent Bit only, after a Job applies the Fluent Bit CRDs from the operator's tag": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"fluent-operator": {
			type: "helmchart"
			dependsOn: [=~"^fluent-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "fluent-operator", repoURL: "https://fluent.github.io/helm-charts", version: "4.5.0"}
				release: {name: "fluent-operator", namespace: "fluent"}
				options: includeCRDs: false
				values: {
					containerRuntime: "containerd"
					Kubernetes:       true
					operator: disableComponentControllers: "fluentd"
					fluentd: enable:                       false
					fluentbit: enable:                     false
				} @exact()
			}
		}
		"fluent-bit": {
			type: "helmchart"
			dependsOn: [=~"^fluent-operator-crds-[0-9a-f]{10}$", "fluent-operator"] @exact()
			properties: {
				chart: {source: "fluent-operator", repoURL: "https://fluent.github.io/helm-charts", version: "4.5.0"}
				release: {name: "fluent-bit", namespace: "fluent"}
				options: includeCRDs: false
				values: {
					containerRuntime: "containerd"
					Kubernetes:       true
					operator: enable: false
					fluentd: enable:  false
					fluentbit: {
						enable:   true
						logLevel: "info"
						// The agents' own logs are never collected, so what they log about sending can't loop back.
						annotations: "fluentbit.io/exclude": "true"
						namespaceFluentBitCfgSelector: matchLabels: "fluent-bit.addons.oam.dev/pipeline": "true"
						tolerations: [{operator: "Exists"}]
						input: {
							tail: storageType: "filesystem"
							systemd: enable:   false
						}
						filter: {
							kubernetes: {labels: true, annotations: true, k8sLoggingParser: true, k8sLoggingExclude: true, mergeLog: true, keepLog: true}
							systemd: enable:   false
							multiline: enable: false
						}
						service: storage: {path: "/fluent-bit/tail/buffer", sync: "normal", checksum: "off", backlogMemLimit: "5M"}
						// Outputs come only from the addon's outputs parameter.
						output: {es: enable: false, kafka: enable: false, loki: enable: false, stdout: enable: false}
					} @exact()
				} @exact()
			}
		}
		"fluent-operator-crds-access": type: "k8s-objects"
	}
}

"disabling deletes the agents' FluentBit before the operator, which removes its finalizer": test.#AddonRender & {
	addon: ".."
	expect: components: "fluent-bit": dependsOn: ["fluent-operator"] @contains()
	expect: application: spec: policies: [{
		type: "garbage-collect"
		properties: order: "dependency"
	}] @contains()
}

"applies the CRDs of the operator release the chart version names, read from the chart index": test.#AddonRender & {
	addon: ".."
	expect: components: "fluent-operator": dependsOn: [=~"^fluent-operator-crds-[0-9a-f]{10}$"]
	expect: components: [=~"^fluent-operator-crds-[0-9a-f]{10}$"]: {
		type: "task"
		dependsOn: ["fluent-operator-crds-access"]
		properties: {
			image: =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
			env: [
				{name: "HOME", value: "/tmp"},
				{name: "FIELD_MANAGER", value: "fluent-operator-addon"},
				{name: "CHART_VERSION", value: "4.5.0"},
				{name: "CHART_INDEX", value: "https://fluent.github.io/helm-charts/index.yaml"},
				{name: "CRDS_URL", value: "https://raw.githubusercontent.com/fluent/fluent-operator"},
				{name: "CRD_PLURALS", value: _crdPlurals},
			] @exact()
			cmd: ["sh", "-c", =~#"yq '\.entries\."fluent-operator"\[\] \| select\(\.version == env\(CHART_VERSION\)\) \| \.appVersion'"#]
		}
	}
}

"the CRDs Job's script finds the operator's tag, downloads every file before applying, and applies server-side": test.#AddonRender & {
	addon: ".."
	expect: components: [=~"^fluent-operator-crds-[0-9a-f]{10}$"]: properties: cmd: ["sh", "-c", =~#"(?s)curl -fsSL "\$CHART_INDEX".*app=\$\{app#v\}.*for p in \$CRD_PLURALS.*/v\$app/charts/fluent-operator/crds/fluentbit\.fluent\.io_\$p\.yaml.*kubectl apply --server-side --force-conflicts --field-manager="\$FIELD_MANAGER" -f /tmp/crds/"#]
}

"a CRDs mirror and a chart mirror reach the Job": test.#AddonRender & {
	addon: ".."
	parameter: {crdsURL: "https://mirror.example.com/fluent-operator", chart: repoURL: "https://charts.example.com/fluent"}
	expect: components: [=~"^fluent-operator-crds-[0-9a-f]{10}$"]: properties: env: [
		_, _, _,
		{name: "CHART_INDEX", value: "https://charts.example.com/fluent/index.yaml"},
		{name: "CRDS_URL", value: "https://mirror.example.com/fluent-operator"},
		_,
	]
}

"checks one log tailer per cluster ahead of the deploy": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		workflow: {
			steps: [
				{name: "install-owners", type: "fluent-bit-install-check"},
				{name: "fluent-bit-check", type: "fluent-bit-tailer-check"},
				{name: "deploy-fluent-bit", type: "deploy", properties: policies: ["fluent-bit-components", "deploy-fluent-bit"]},
				{name: "crate-fluent-bit"},
			] @exact()
		}
		policies: [{type: "override", name: "fluent-bit-components"}, ...] @contains()
	}
}

"deploys to every cluster by default, and to those named": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["eu-1", "us-1"]
	expect: application: spec: {
		policies: [{name: "deploy-fluent-bit", type: "topology", properties: clusters: ["eu-1", "us-1"]}] @contains()
	}
}

"the definitions alone with chartInstall false: no chart, no CRDs Job, no platform objects or tailer check, the admission policy still": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: components: {
		"fluent-operator"?:     _|_
		"fluent-bit-platform"?: _|_
		"fluent-bit-tenancy": type: "k8s-objects"
	}
}

"installs through Flux HelmReleases, without the chart's CRDs, the agents' release a component after the operator's": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: {
		"fluent-operator": {
			type: "k8s-objects"
			properties: objects: [{kind: "HelmRepository"}, {
				kind: "HelmRelease"
				metadata: name: "fluent-operator"
				spec: {
					chart: spec: {chart: "fluent-operator", version: "4.5.0"}
					install: crds: "Skip"
					values: fluentbit: enable: false
				}
			}] @exact()
		}
		"fluent-bit": {
			type: "k8s-objects"
			dependsOn: [=~"^fluent-operator-crds-[0-9a-f]{10}$", "fluent-operator"] @exact()
			properties: objects: [{
				kind: "HelmRelease"
				metadata: name: "fluent-bit"
				spec: {
					releaseName: "fluent-bit"
					chart: spec: {chart: "fluent-operator", version: "4.5.0"}
					dependsOn: [{name: "fluent-operator", namespace: "vela-system"}]
					install: crds: "Skip"
					values: operator: enable: false
				}
			}] @exact()
		}
	}
	expect: application: spec: policies: [{type: "garbage-collect", properties: order: "dependency"}] @contains()
}

"installs through Argo CD Applications, without the chart's CRDs, the agents' release a component after the operator's": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: {
		"fluent-operator": {
			type: "k8s-objects"
			properties: objects: [{
				kind: "Application"
				metadata: name: "fluent-operator"
				spec: source: {chart: "fluent-operator", targetRevision: "4.5.0", helm: skipCrds: true}
			}] @exact()
		}
		"fluent-bit": {
			type: "k8s-objects"
			dependsOn: [=~"^fluent-operator-crds-[0-9a-f]{10}$", "fluent-operator"] @exact()
			properties: objects: [{
				kind: "Application"
				metadata: name: "fluent-bit"
				spec: source: {chart: "fluent-operator", targetRevision: "4.5.0", helm: {releaseName: "fluent-bit", skipCrds: true}}
			}] @exact()
		}
	}
	expect: application: spec: policies: [{type: "garbage-collect", properties: order: "dependency"}] @contains()
}

"refuses a version range, since the CRDs Job applies one release's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "^4.5.0"
	expect: error:      =~"is a range, and the CRDs Job applies one release's CRDs"
}

"refuses a chart older than 4.5.0, the first to run ClusterFilters after the namespaced ones": test.#AddonRender & {
	addon: ".."
	parameter: version: "4.4.0"
	expect: error:      =~"older than 4.5.0"
}

"refuses another major": test.#AddonRender & {
	addon: ".."
	parameter: version: "5.0.0"
	expect: error:      =~"version 5.0.0 is major 5: this addon has definitions for major 4"
}

"fluentBitImage picks the agents' Fluent Bit": test.#AddonRender & {
	addon: ".."
	parameter: fluentBitImage: "5.2.2"
	expect: components: "fluent-bit": properties: values: fluentbit: image: tag: "5.2.2"
}

"podMetadata: annotations kept on the records, labels off": test.#AddonRender & {
	addon: ".."
	parameter: podMetadata: {labels: false, annotations: true}
	expect: components: "fluent-bit": properties: values: fluentbit: filter: kubernetes: {labels: false, annotations: true}
}

"podDirectives false: no pod picks a parser or opts out": test.#AddonRender & {
	addon: ".."
	parameter: podDirectives: false
	expect: components: "fluent-bit": properties: values: fluentbit: filter: kubernetes: {k8sLoggingParser: false, k8sLoggingExclude: false}
}

"nodeLogs reads the journal": test.#AddonRender & {
	addon: ".."
	parameter: nodeLogs: true
	expect: components: "fluent-bit": properties: values: fluentbit: {
		input: systemd: enable:  true
		filter: systemd: enable: true
	}
}

"memory buffering: no storage on the nodes": test.#AddonRender & {
	addon: ".."
	parameter: buffer: type: "memory"
	expect: components: "fluent-bit": properties: values: fluentbit: {
		input: tail: storageType: "memory"
		service?: _|_
	}
}

"multiline joins stack traces": test.#AddonRender & {
	addon: ".."
	parameter: multiline: true
	expect: components: "fluent-bit": properties: values: fluentbit: filter: multiline: enable: true
}

"logLevel reaches the agents, in the operator's words": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "warning"
	expect: components: "fluent-bit": properties: values: fluentbit: logLevel: "warning"
}

"monitoring turns on both ServiceMonitors": test.#AddonRender & {
	addon: ".."
	parameter: monitoring: true
	expect: components: {
		"fluent-operator": properties: values: operator: serviceMonitor: enable: true
		"fluent-bit": properties: values: fluentbit: serviceMonitor: enable:     true
	}
}

"the agents' pod settings": test.#AddonRender & {
	addon: ".."
	parameter: {
		resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "512Mi"}
		nodeSelector: pool: "general"
		tolerations: [{key: "dedicated", operator: "Equal", value: "logs", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/os", operator: "In", values: ["linux"]}]}]
		priorityClassName: "system-node-critical"
	}
	expect: components: "fluent-bit": properties: values: fluentbit: {
		resources: {requests: {cpu: "50m", memory: "64Mi"}, limits: memory: "512Mi"}
		nodeSelector: pool: "general"
		tolerations: [{key: "dedicated", operator: "Equal", value: "logs", effect: "NoSchedule"}] @exact()
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "kubernetes.io/os", operator: "In", values: ["linux"]}]}]
		priorityClassName: "system-node-critical"
	}
}

"operatorResources size the operator": test.#AddonRender & {
	addon: ".."
	parameter: operatorResources: limits: memory: "128Mi"
	expect: components: "fluent-operator": properties: values: operator: resources: limits: memory: "128Mi"
}

"a registry mirror and pull secrets for both images": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com", imagePullSecrets: ["mirror-pull"]}
	expect: components: {
		"fluent-operator": properties: values: operator: {image: registry: "registry.example.com", imagePullSecrets: [{name: "mirror-pull"}]}
		"fluent-bit": properties: values: fluentbit: {image: registry: "registry.example.com", imagePullSecrets: [{name: "mirror-pull"}]}
	}
}

"teamPipelines false: the agents read no team's FluentBitConfig": test.#AddonRender & {
	addon: ".."
	parameter: teamPipelines: false
	expect: components: "fluent-bit": properties: values: fluentbit: {
		namespaceFluentBitCfgSelector: {
			matchExpressions: [
				{key: "fluent-bit.addons.oam.dev/pipeline", operator: "In", values: ["true"]},
				{key: "fluent-bit.addons.oam.dev/pipeline", operator: "NotIn", values: ["true"]},
			]
		} @exact()
	}
}

"values win over a parameter, and can turn Fluentd back on": test.#AddonRender & {
	addon: ".."
	parameter: {
		logLevel: "warning"
		values: {
			"fluent-operator": fluentd: enable: true
			"fluent-bit": fluentbit: logLevel:  "debug"
		}
	}
	expect: components: {
		"fluent-operator": properties: values: fluentd: enable: true
		"fluent-bit": properties: values: fluentbit: logLevel:  "debug"
	}
}

"values can't put the agents in the operator's release": test.#AddonRender & {
	addon: ".."
	parameter: values: "fluent-operator": fluentbit: enable: true
	expect: error: =~"conflicting values (true and false|false and true)"
}

"values can't put the operator in the agents' release": test.#AddonRender & {
	addon: ".."
	parameter: values: "fluent-bit": operator: enable: true
	expect: error: =~"conflicting values (true and false|false and true)"
}

"the platform component: the drop filter, the logfmt parser, and nothing else with no outputs": test.#AddonRender & {
	addon: ".."
	expect: components: "fluent-bit-platform": {
		type: "k8s-objects"
		dependsOn: [=~"^fluent-operator-crds-[0-9a-f]{10}$"] @exact()
		properties: {
			objects: [{
				apiVersion: "fluentbit.fluent.io/v1alpha2"
				kind:       "ClusterFilter"
				metadata: {name: "fluent-bit-drop", labels: "fluentbit.fluent.io/enabled": "true"}
				spec: {
					match:   "kube.*"
					ordinal: 100
					filters: [{lua: {
						call: "drop"
						code: =~"(?s)local KEEP_ANNOTATIONS = false.*fluent-bit\\.addons\\.oam\\.dev/drop-levels.*fluent-bit\\.addons\\.oam\\.dev/drop-paths"
					}}]
				}
			}, {
				apiVersion: "fluentbit.fluent.io/v1alpha2"
				kind:       "ClusterParser"
				metadata: {name: "logfmt", labels: "fluentbit.fluent.io/enabled": "true"}
				spec: logfmt: {}
			}] @exact()
		}
	}
}

"the drop filter keeps pod annotations on the records when podMetadata asks for them": test.#AddonRender & {
	addon: ".."
	parameter: podMetadata: annotations: true
	expect: components: "fluent-bit-platform": properties: objects: [{spec: filters: [{lua: code: =~"local KEEP_ANNOTATIONS = true"}]}, _]
}

"a loki output, to every namespace's logs, labelled by namespace, app and component": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "loki", type: "loki", host: "loki.o11y-system.svc"}]
	expect: components: "fluent-bit-platform": properties: {
		objects: [_, _, {
			apiVersion: "fluentbit.fluent.io/v1alpha2"
			kind:       "ClusterOutput"
			metadata: {name: "fluent-bit-loki", labels: "fluentbit.fluent.io/enabled": "true"}
			spec: {
				matchRegex:  _everyNamespace
				alias:       "loki"
				retry_limit: "no_limits"
				loki: {
					host: "loki.o11y-system.svc"
					port: 3100
					labels: [
						"namespace=$kubernetes['namespace_name']",
						"app=$kubernetes['labels']['app.oam.dev/name']",
						"component=$kubernetes['labels']['app.oam.dev/component']",
					] @exact()
					lineFormat:     "json"
					totalLimitSize: "1G"
				} @exact()
			} @exact()
		}] @exact()
	}
}

"an output narrowed to some namespaces reads the namespace from the tag": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "alerts", type: "stdout", namespaces: ["payments", "shop"]}]
	expect: components: "fluent-bit-platform": properties: objects: [_, _, {
		metadata: name: "fluent-bit-alerts"
		spec: {
			matchRegex: #"^(?:[0-9a-f]{32}\.)?kube\.var\.log\.containers\.[^_]+_(?:payments|shop)_"#
			stdout: {format: "json_lines"} @exact()
		}
	}]
}

"node logs reach the outputs that take every namespace, not those narrowed": test.#AddonRender & {
	addon: ".."
	parameter: {
		nodeLogs: true
		outputs: [{name: "all", type: "stdout"}, {name: "some", type: "stdout", namespaces: ["shop"]}]
	}
	expect: components: "fluent-bit-platform": properties: objects: [_, _, {
		spec: matchRegex: #"^(?:(?:[0-9a-f]{32}\.)?kube|service)\."#
	}, {
		spec: matchRegex: #"^(?:[0-9a-f]{32}\.)?kube\.var\.log\.containers\.[^_]+_(?:shop)_"#
	}]
}

// _ref is a credential as the operator reads it: a key of the credentials Secret in the fluent namespace.
_ref: {
	_key: string
	out: valueFrom: secretKeyRef: {name: "fluent-bit-output-credentials", key: _key}
}

"each type's credentials are Secret keys the operator reads, never values": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [
		{name: "lk", type: "loki", host: "loki", tls: true, path: "/loki/api/v1/push", credentials: keys: {httpUser: "u", httpPassword: "p", bearerToken: "b", tenantID: "t"}},
		{name: "otel", type: "opentelemetry", host: "collector", headers: "X-Scope": "platform", credentials: keys: {httpUser: "u", httpPassword: "p"}},
		{name: "es", type: "elasticsearch", host: "es", index: "logs", credentials: keys: {httpUser: "u", httpPassword: "p", cloudAuth: "c"}},
		{name: "os", type: "opensearch", host: "os", credentials: keys: {httpUser: "u", httpPassword: "p"}},
		{name: "web", type: "http", host: "collector", path: "/ingest", credentials: keys: {httpUser: "u", httpPassword: "p"}},
		{name: "dd", type: "datadog", service: "shop", tags: "env:prod", credentials: keys: apiKey: "k"},
		{name: "spl", type: "splunk", host: "splunk", index: "main", credentials: keys: splunkToken: "s"},
		{name: "fwd", type: "forward", host: "fluentd", credentials: keys: {username: "u", password: "p"}},
	]
	expect: components: "fluent-bit-outputs": {
		type: "k8s-objects"
		dependsOn: ["fluent-bit-platform"] @exact()
		properties: {
			objects: [{
				metadata: name: "fluent-bit-lk"
				spec: {
					loki: {
						host: "loki"
						port: 3100
						uri:  "/loki/api/v1/push"
						labels: [_, _, _]
						lineFormat: "json"
						tls: verify: true
						httpUser: (_ref & {_key: "u"}).out
						httpPassword: (_ref & {_key: "p"}).out
						bearerToken: (_ref & {_key: "b"}).out
						tenantID: (_ref & {_key: "t"}).out
						totalLimitSize: "1G"
					} @exact()
				}
			}, {
				spec: {
					opentelemetry: {
						host:    "collector"
						port:    4318
						logsUri: "/v1/logs"
						header: "X-Scope": "platform"
						httpUser: (_ref & {_key: "u"}).out
						httpPassword: (_ref & {_key: "p"}).out
						totalLimitSize: "1G"
					} @exact()
				}
			}, {
				spec: {
					es: {
						host:             "es"
						port:             9200
						index:            "logs"
						suppressTypeName: "On"
						replaceDots:      true
						httpUser: (_ref & {_key: "u"}).out
						httpPassword: (_ref & {_key: "p"}).out
						cloudAuthSecret: (_ref & {_key: "c"}).out
						totalLimitSize: "1G"
					} @exact()
				}
			}, {
				spec: {
					opensearch: {
						host:             "os"
						port:             9200
						index:            "fluent-bit"
						suppressTypeName: true
						replaceDots:      true
						httpUser: (_ref & {_key: "u"}).out
						httpPassword: (_ref & {_key: "p"}).out
						totalLimitSize: "1G"
					} @exact()
				}
			}, {
				spec: {
					http: {
						host:   "collector"
						port:   80
						uri:    "/ingest"
						format: "json_lines"
						httpUser: (_ref & {_key: "u"}).out
						httpPassword: (_ref & {_key: "p"}).out
						totalLimitSize: "1G"
					} @exact()
				}
			}, {
				// Datadog's output has no disk limit of its own.
				spec: {
					datadog: {
						host:     "http-intake.logs.datadoghq.com"
						tls:      true
						compress: "gzip"
						apikey: (_ref & {_key: "k"}).out
						dd_service: "shop"
						dd_source:  "kubernetes"
						dd_tags:    "env:prod"
					} @exact()
				}
			}, {
				spec: {
					splunk: {
						host:       "splunk"
						port:       8088
						eventIndex: "main"
						splunkToken: (_ref & {_key: "s"}).out
						totalLimitSize: "1G"
					} @exact()
				}
			}, {
				spec: {
					forward: {
						host: "fluentd"
						port: 24224
						username: (_ref & {_key: "u"}).out
						password: (_ref & {_key: "p"}).out
						totalLimitSize: "1G"
					} @exact()
				}
			}] @exact()
		}
	}
}

"an s3 output writes as the agents' own identity": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "arch", type: "s3", bucket: "acme-logs", region: "eu-west-1", endpoint: "http://seaweedfs-s3.storage.svc:8333"}]
	expect: components: "fluent-bit-platform": properties: objects: [_, _, {
		spec: {
			s3: {
				Bucket:        "acme-logs"
				Region:        "eu-west-1"
				Endpoint:      "http://seaweedfs-s3.storage.svc:8333"
				TotalFileSize: "50M"
				UploadTimeout: "1m"
				UsePutObject:  true
			} @exact()
		}
	}]
}

"outputs with credentials go after a step that waits for every key they name, on the hub": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [
		{name: "loki", type: "loki", host: "loki"},
		{name: "dd", type: "datadog", credentials: keys: apiKey: "datadog-api-key"},
		{name: "fwd", type: "forward", host: "fluentd", credentials: keys: {username: "fwd-user", password: "fwd-password"}},
	]
	expect: {
		components: {
			"fluent-bit-platform": properties: {
				objects: [_, _, {metadata: name: "fluent-bit-loki"}] @exact()
			}
			"fluent-bit-outputs": properties: {
				objects: [{metadata: name: "fluent-bit-dd"}, {metadata: name: "fluent-bit-fwd"}] @exact()
			}
		}
		application: spec: {
			policies: [{
				type: "override"
				name: "fluent-bit-components-first"
				properties: {
					selector: ["fluent-bit-outputs"] @contains() @not()
				}
			}] @contains()
		}
		application: spec: workflow: {
			steps: [
				{name: "install-owners"},
				{name: "fluent-bit-check"},
				{name: "deploy-fluent-bit", type: "deploy", properties: policies: ["fluent-bit-components-first", "deploy-fluent-bit"]},
				{
					name: "fluent-bit-credentials"
					type: "fluent-bit-credentials-wait"
					properties: {namespace: "fluent", secret: "fluent-bit-output-credentials", keys: ["datadog-api-key", "fwd-password", "fwd-user"]}
				},
				{name: "deploy-fluent-bit-outputs", type: "deploy", properties: policies: ["fluent-bit-components", "deploy-fluent-bit"]},
				{name: "crate-fluent-bit"},
			] @exact()
		}
	}
}

"memory buffering: outputs keep Fluent Bit's own retry limit and no disk limit": test.#AddonRender & {
	addon: ".."
	parameter: {buffer: type: "memory", outputs: [{name: "lk", type: "loki", host: "loki"}]}
	expect: components: "fluent-bit-platform": properties: objects: [_, _, {
		spec: {
			retry_limit?: _|_
			loki: totalLimitSize?: _|_
		}
	}]
}

"outputLimit caps each output's share of a node's disk": test.#AddonRender & {
	addon: ".."
	parameter: {buffer: outputLimit: "250M", outputs: [{name: "lk", type: "loki", host: "loki"}]}
	expect: components: "fluent-bit-platform": properties: objects: [_, _, {spec: loki: totalLimitSize: "250M"}]
}

"refuses two outputs of one name": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "loki", type: "loki", host: "a"}, {name: "loki", type: "loki", host: "b"}]
	expect: error: =~"outputs names loki more than once"
}

"refuses an output that needs a host without one": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "loki", type: "loki"}]
	expect: error: =~"output loki needs a host"
}

"refuses a credential header, saying why": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "otel", type: "opentelemetry", host: "c", headers: Authorization: "Bearer abc"}]
	expect: error: =~"output otel: headers Authorization is a credential, which Fluent Bit reads only from the agents' environment"
}

"refuses an environment variable in a header": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "otel", type: "opentelemetry", host: "c", headers: "X-Scope": "${HOSTNAME}"}]
	expect: error: =~"headers"
}

"refuses a credential the type doesn't take": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "dd", type: "datadog", credentials: keys: httpPassword: "p"}]
	expect: error: =~"output dd: a datadog output takes credentials apiKey, not httpPassword"
}

"refuses credentials on s3, which writes as the agents' own identity": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "a", type: "s3", bucket: "bucket-a", region: "eu-west-1", credentials: keys: httpUser: "a"}]
	expect: error: =~"credentials"
}

"never renders a credential's value: a value where a key name goes is refused by its type": test.#AddonRender & {
	addon: ".."
	parameter: outputs: [{name: "lk", type: "loki", host: "loki", credentials: keys: httpPassword: "hunter2 with spaces"}]
	expect: error: =~"keys"
}

"refuses warn, which the operator's CRD doesn't take": test.#AddonRender & {
	addon: ".."
	parameter: logLevel: "warn"
	expect: error: =~"logLevel"
}

"values can't turn the agents off": test.#AddonRender & {
	addon: ".."
	parameter: values: "fluent-bit": fluentbit: enable: false
	expect: error: =~"conflicting values (true and false|false and true)"
}
