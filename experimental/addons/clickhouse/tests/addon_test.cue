import "vela/test"

"installs the operators, then ClickStack with its passwords from the values Secret, after the credentials Job": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"clickstack-operators": {
			type: "helmchart"
			properties: chart: {source: "clickstack-operators", version: "1.1.1"}
		}
		clickstack: {
			type: "helmchart"
			dependsOn: ["clickstack-operators", =~"^clickstack-credentials-[0-9a-f]{8}$"]
			properties: {
				chart: {source: "clickstack", repoURL: "https://clickhouse.github.io/ClickStack-helm-charts", version: "3.9.0"}
				release: {name: "clickstack", namespace: "clickstack"}
				valuesFrom: [{kind: "Secret", name: "clickstack-values", namespace: "vela-system", key: "values.yaml"}]
				values: clickstack: config: HYPERDX_OTEL_EXPORTER_TABLES_TTL: "720h"
				values: clickstack: secrets?: _|_
			}
		}
		"clickstack-owner": {
			type: "task"
			properties: env: [_, {name: "URL", value: "http://clickstack-app.clickstack.svc:3000"}, {valueFrom: secretKeyRef: {name: "clickstack-credentials", key: "owner-email"}}, _]
		}
	}
}

"keeps ClickHouse's default user to its own pods": test.#AddonRender & {
	addon: ".."
	expect: components: clickstack: properties: values: clickhouse: cluster: spec: settings: extraUsersConfig: users: default: networks: ip: ["::1", "127.0.0.1"]
}

"fences the collector and ClickHouse to ClickStack's namespace and the vector relay's": test.#AddonRender & {
	addon: ".."
	parameter: vectorNamespace: "logging"
	expect: components: clickstack: properties: values: {
		additionalManifests: [{
			kind: "NetworkPolicy"
			metadata: name: "clickstack-otel-collector"
			spec: ingress: [{from: [{namespaceSelector: matchExpressions: [{values: ["clickstack", "logging"]}]}]}]
		}, {
			kind: "NetworkPolicy"
			metadata: name: "clickstack-clickhouse"
		}] @contains()
	}
}

"a team view is a ClickHouse user limited to its namespace's logs, a MongoDB user of its own, and a HyperDX": test.#AddonRender & {
	addon: ".."
	parameter: teamViews: "team-a": frontendURL: "https://logs.team-a.example.com"
	expect: components: {
		clickstack: properties: values: {
			clickhouse: cluster: spec: settings: extraUsersConfig: users: team_a: {
				password: "{{ dig \"kubevela\" \"teams\" \"team-a\" \"clickhousePassword\" \"\" .Values.AsMap }}"
				grants: [{query: "GRANT SELECT ON default.otel_logs"}]
				databases: default: otel_logs: filter: "ResourceAttributes['k8s.namespace.name'] = 'team-a'"
			}
			mongodb: spec: {
				users: [{name: "hyperdx"}, {name: "clickstack-team-team-a", db: "admin", passwordSecretRef: name: "clickstack-team-team-a", roles: [{name: "dbOwner", db: "clickstack-team-team-a"}]}] @exact()
			}
			additionalManifests: [_, _, {
				kind: "Secret"
				metadata: name:        "clickstack-team-team-a"
				stringData: MONGO_URI: "mongodb://clickstack-team-team-a:{{ dig \"kubevela\" \"teams\" \"team-a\" \"mongodbPassword\" \"\" .Values.AsMap | urlquery }}@clickstack-mongodb-svc:27017/clickstack-team-team-a?authSource=admin"
			}, {
				kind: "Deployment"
				spec: template: spec: containers: [{env: [{name: "FRONTEND_URL", value: "https://logs.team-a.example.com"}] @contains()}]
			}, {kind: "Service"}, {metadata: name: "clickstack-clickhouse-keys"}] @exact()
		}
		"clickstack-owner-team-a": properties: env: [_, {value: "http://clickstack-team-team-a.clickstack.svc:3000"}, {valueFrom: secretKeyRef: name: "clickstack-team-team-a"}, _]
	}
}

"the credentials Job is named for what it writes, so a team added runs it again": test.#AddonRender & {
	addon: ".."
	parameter: teamViews: "team-a": {}
	// Without the team it is clickstack-credentials-b9552311.
	expect: components: "clickstack-credentials-192fa000": properties: {
		env: [_, _, _, {name: "TEAMS", value: "team-a"}] @exact()
	}
}

"Flux reads the values Secret beside its HelmRelease, after the credentials Job": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: clickstack: {
		dependsOn: [=~"^clickstack-credentials-"]
		properties: objects: [_, _, {
			kind: "HelmRelease"
			metadata: name: "clickstack"
			spec: {
				dependsOn: [{name: "clickstack-operators"}]
				valuesFrom: [{kind: "Secret", name: "clickstack-values", valuesKey: "values.yaml"}]
			}
		}]
	}
}

"on Argo CD the workflow reads the values the credentials Job wrote into the Application, then signs the owners up": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: {
			clickstack: {
				dependsOn?: _|_
				inputs: [{from: "clickstack-values", parameterKey: "objects[1].spec.source.helm.values"}]
			}
		}
		application: spec: {
			components: [{
				name: =~"^clickstack-credentials-"
				properties: env: [_, _, _, _, {name: "CHART_VALUES", value: =~"\"FRONTEND_URL\":\"http://localhost:3000\""}]
			}] @contains()
			workflow: {
				steps: [
					{name: "install-owners"},
					{name: "deploy-credentials", properties: policies: ["clickstack-credentials"]},
					{name: "read-values", type: "read-object", outputs: [{name: "clickstack-values"}]},
					{name: "install", type: "apply-component", properties: component: "clickstack"},
					{name: "deploy-owners", properties: policies: ["clickstack-owners"]},
					{name: "install-ready"},
					{name: "crate-clickhouse"},
				] @exact()
			}
			policies: [{name: "clickstack-owners", properties: selector: ["clickstack-owner"]}] @contains()
		}
	}
}

"logs=false installs ClickHouse's operator alone, for Applications' own clusters": test.#AddonRender & {
	addon: ".."
	parameter: logs: false
	expect: components: {
		"clickstack-operators": properties: chart: {source: "clickstack-operators", version: "1.1.1"}
		clickstack?:          _|_
		"clickstack-access"?: _|_
		"clickstack-owner"?:  _|_
	}
}

"logs=false on Argo CD has no workflow steps of its own": test.#AddonRender & {
	addon: ".."
	parameter: {logs: false, installWith: "argo"}
	expect: application: spec: {
		policies: [{name: "clickstack-credentials"}] @contains() @not()
		workflow: steps: [{name: "read-values"}] @contains() @not()
	}
}

"an upgrade from 1.x leaves the Altinity operator and its CRDs running, and takes 1.x's parameters": test.#AddonRender & {
	addon: ".."
	parameter: {name: "addon-clickhouse", serviceType: "ClusterIP", grafanaDashbord: false}
	expect: application: spec: policies: [{
		name: "keep-1x-operator"
		type: "garbage-collect"
		properties: rules: [{
			selector: componentNames: ["ck-operator", "ck-dashboard", "grafana-dashboard-clickhouse-operator"]
			propagation: "orphan"
		}]
	}] @contains()
}

"keeps the operator's keys for ClickHouse and its Keeper across a disable, so enabling again reaches the kept Keeper": test.#AddonRender & {
	addon: ".."
	expect: {
		components: clickstack: properties: values: {
			clickhouse: cluster: spec: externalSecret: {name: "clickstack-clickhouse-keys", policy: "Manage"}
			additionalManifests: [{
				apiVersion: "v1"
				kind:       "Secret"
				metadata: {
					name: "clickstack-clickhouse-keys"
					annotations: {
						"helm.sh/resource-policy":           "keep"
						"argocd.argoproj.io/sync-options": "Delete=false"
					}
				}
				data?: _|_
			}] @contains()
		}
		application: spec: policies: [{
			type: "garbage-collect"
			properties: rules: [{
				selector: {componentNames: ["clickstack"], resourceTypes: ["Secret"], resourceNames: ["clickstack-clickhouse-keys"]}
				strategy: "never"
			}] @contains()
		}] @contains()
	}
}
