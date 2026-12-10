package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"list"
	"strings"
)

// ClickStack's namespace is fixed: the vector addon's sinks and the NetworkPolicies name it.
_namespace: _install.namespace

_install: {
	name:      "clickstack"
	namespace: "clickstack"
	chart: {
		source:     "clickstack"
		repoURL:    "https://clickhouse.github.io/ClickStack-helm-charts"
		version:    parameter.version
		minVersion: "3.9.0"
	}
	// ClickHouse's operator and MongoDB's come from the clickhouse and mongodb addons.
	charts: [{
		name:   "clickstack"
		values: _values
		// The passwords, which Argo CD can't read from a Secret: there the addon's own steps write them in.
		valuesFrom: ["clickstack-values"]
		if parameter.installWith != "argo" {waitFor: [_credentials.name]}
		health: [{resource: {kind: "Deployment", name: "clickstack-app"}, condition: type: "Available"}]
	}]
}

// _stack is whether ClickStack installs, with its credentials and owners.
_stack: parameter.chartInstall

// None when teamViews is left out.
_teamViews: *parameter.teamViews | {}
_teams: list.SortStrings([for t, _ in _teamViews {t}])

// _user is a team's ClickHouse user: its namespace, with underscores for hyphens.
#User: {
	_t:  string
	out: strings.Replace(_t, "-", "_", -1)
}

// _secret reads one of a team's passwords from the values the credentials Job writes.
#Secret: {
	_t:   string
	_key: string
	// dig, as the values are missing when the admission webhook renders the chart ahead of the credentials Job.
	out: "{{ dig \"kubevela\" \"teams\" \(json.Marshal(_t)) \(json.Marshal(_key)) \"\" .Values.AsMap }}"
}

// The logs source HyperDX's team views offer, on the platform's ClickHouse.
_logsSource: [{
	from: {databaseName: "default", tableName: "otel_logs"}
	kind:                              "log"
	name:                              "Logs"
	timestampValueExpression:          "Timestamp"
	displayedTimestampValueExpression: "Timestamp"
	implicitColumnExpression:          "Body"
	serviceNameExpression:             "ServiceName"
	bodyExpression:                    "Body"
	eventAttributesExpression:         "LogAttributes"
	resourceAttributesExpression:      "ResourceAttributes"
	defaultTableSelectExpression:      "Timestamp,ServiceName,SeverityText,Body"
	severityTextExpression:            "SeverityText"
	traceIdExpression:                 "TraceId"
	spanIdExpression:                  "SpanId"
	connection:                        "Platform ClickHouse"
}]

// A team's view: its own HyperDX, in ClickStack's namespace, on the platform's MongoDB with a database of its own, reading
// ClickHouse as the team's user.
#TeamView: {
	_t: string
	let T = _t
	let N = "clickstack-team-\(_t)"
	let Labels = {"app.kubernetes.io/name": "clickstack-team-view", "app.kubernetes.io/instance": N}
	let Pw = (#Secret & {_t: T, _key: "mongodbPassword"}).out
	out: [{
		apiVersion: "v1"
		kind:       "Secret"
		metadata: name: N
		type: "Opaque"
		stringData: {
			// The MongoDB operator reads the user's password from this key.
			password:            Pw
			MONGO_URI:           "mongodb://\(N):\(strings.Replace(Pw, " }}", " | urlquery }}", 1))@clickstack-mongodb-svc:27017/\(N)?authSource=admin"
			DEFAULT_CONNECTIONS: """
				[{"name": "Platform ClickHouse", "host": "http://clickstack-clickhouse-clickhouse-headless:8123", "port": 8123, "username": \(json.Marshal((#User & {_t: T}).out)), "password": \(strings.Replace((#Secret & {_t: T, _key: "clickhousePassword"}).out, " }}", " | toJson }}", 1))}]
				"""
			HYPERDX_API_KEY: (#Secret & {_t: T, _key: "apiKey"}).out
			EXPRESS_SESSION_SECRET: (#Secret & {_t: T, _key: "sessionSecret"}).out
		}
	}, {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: N, labels: Labels}
		spec: {
			replicas: 1
			selector: matchLabels: Labels
			template: {
				metadata: labels: Labels
				// A HyperDX started before the MongoDB operator has made its user stays unable to sign anyone in.
				spec: initContainers: [{
					name:  "wait-for-mongodb-user"
					image: "quay.io/mongodb/mongodb-community-server:{{ .Values.mongodb.spec.version }}-ubi8"
					envFrom: [{secretRef: name: N}]
					env: [{name: "HOME", value: "/tmp"}]
					command: ["sh", "-c", "until mongosh --quiet \"$MONGO_URI\" --eval 'db.runCommand({ping: 1})' >/dev/null 2>&1; do echo waiting for the MongoDB user of this view; sleep 5; done"]
				}]
				spec: containers: [{
					name:  "app"
					image: "{{ .Values.clickstack.deployment.image.repository }}:{{ .Values.clickstack.deployment.image.tag | default .Chart.AppVersion }}"
					ports: [{name: "app-port", containerPort: 3000}, {name: "api-port", containerPort: 8000}]
					envFrom: [{secretRef: name: N}]
					env: [
						{name: "APP_PORT", value: "3000"},
						{name: "API_PORT", value: "8000"},
						{name: "HYPERDX_APP_PORT", value: "3000"},
						{name: "HYPERDX_API_PORT", value: "8000"},
						{name: "HYPERDX_LOG_LEVEL", value: "info"},
						{name: "FRONTEND_URL", value: _teamViews[_t].frontendURL},
						{name: "USAGE_STATS_ENABLED", value: "false"},
						{name: "OTEL_SDK_DISABLED", value: "true"},
						{name: "HDX_EXPORTER_ENABLED", value: "false"},
						{name: "ENABLE_PROMQL", value: "false"},
						{name: "NEXT_PUBLIC_ENABLE_PROMQL", value: "false"},
						// Nothing of the platform's own: no collector to manage, no ClickHouse but the team's connection.
						{name: "OPAMP_SERVER_URL", value: ""},
						{name: "OTEL_EXPORTER_OTLP_ENDPOINT", value: ""},
						{name: "CLICKHOUSE_ENDPOINT", value: ""},
						{name: "CLICKHOUSE_SERVER_ENDPOINT", value: ""},
						{name: "CLICKHOUSE_PROMETHEUS_METRICS_ENDPOINT", value: ""},
						{name: "DEFAULT_SOURCES", value: json.Marshal(_logsSource)},
					]
					readinessProbe: httpGet: {path: "/ready", port: 8000}
					livenessProbe: {httpGet: {path: "/health", port: 8000}, initialDelaySeconds: 10, periodSeconds: 30}
					resources: requests: {cpu: "50m", memory: "256Mi"}
				}]
			}
		}
	}, {
		apiVersion: "v1"
		kind:       "Service"
		metadata: name: N
		spec: {
			selector: Labels
			ports: [{name: "app", port: 3000, targetPort: 3000}]
		}
	}]
}

// Only ClickStack's own namespace and the vector addon's relay reach the collector and ClickHouse: the collector takes
// OTLP without a key, and ClickHouse holds every team's logs.
#Fence: {
	_name: string
	_pods: {...}
	_also: *[] | [...string]
	out: {
		apiVersion: "networking.k8s.io/v1"
		kind:       "NetworkPolicy"
		metadata: name: _name
		spec: {
			podSelector: matchLabels: _pods
			policyTypes: ["Ingress"]
			ingress: [{from: [{namespaceSelector: matchExpressions: [{
				key:      "kubernetes.io/metadata.name"
				operator: "In"
				values: [_namespace, parameter.vectorNamespace, for n in _also {n}]
			}]}]}]
		}
	}
}

_values: {
	clickstack: {
		config: {
			FRONTEND_URL:                              parameter.frontendURL
			USAGE_STATS_ENABLED:                       "false"
			HYPERDX_OTEL_EXPORTER_TABLES_TTL:          parameter.retention
			HYPERDX_OTEL_EXPORTER_RECONCILE_TABLE_TTL: "true"
		}
		// The collector takes OTLP before anyone has signed up, as the ingestion key's.
		deployment: env: [
			{name: "ENABLE_INGESTION_API_KEY", value: "true"},
			{name: "INGESTION_API_KEY", valueFrom: secretKeyRef: {name: "clickstack-secret", key: "HYPERDX_API_KEY"}},
		]
	}
	mongodb: spec: users: [{
		name: "hyperdx"
		db:   "hyperdx"
		passwordSecretRef: name: "{{ include \"clickstack.mongodb.fullname\" . }}-password"
		roles: [{name: "dbOwner", db: "hyperdx"}, {name: "clusterMonitor", db: "admin"}]
		scramCredentialsSecretName: "{{ include \"clickstack.mongodb.fullname\" . }}-scram"
	}, for t in _teams {
		name: "clickstack-team-\(t)"
		db:   "admin"
		passwordSecretRef: name: "clickstack-team-\(t)"
		roles: [{name: "dbOwner", db: "clickstack-team-\(t)"}]
		scramCredentialsSecretName: "clickstack-team-\(t)-scram"
	}]
	clickhouse: {
		keeper: spec: dataVolumeClaimSpec: resources: requests: storage: parameter.clickhouse.keeperStorage
		cluster: spec: {
			// The operator's keys, Keeper's identity among them, in a Secret kept on disable: Keeper's kept volume
			// refuses any other identity.
			externalSecret: {name: _keys, policy: "Manage"}
			containerTemplate: resources: {
				requests: {cpu: parameter.clickhouse.cpu, memory: parameter.clickhouse.memory}
				limits: memory: parameter.clickhouse.memory
			}
			dataVolumeClaimSpec: resources: requests: storage: parameter.clickhouse.storage
			settings: extraUsersConfig: users: {
				// default has no password: it answers inside ClickHouse's own pods alone.
				default: networks: ip: ["::1", "127.0.0.1"]
				for t in _teams {
					"\(strings.Replace(t, "-", "_", -1))": {
						password: (#Secret & {_t: t, _key: "clickhousePassword"}).out
						profile: "default"
						// The logs table alone: its attribute rollups carry no namespace to filter on.
						grants: [{query: "GRANT SELECT ON default.otel_logs"}]
						databases: default: otel_logs: filter: "ResourceAttributes['k8s.namespace.name'] = '\(t)'"
					}
				}
			}
		}
	}
	additionalManifests: [
		(#Fence & {_name: "clickstack-otel-collector", _pods: {"app.kubernetes.io/name": "otel-collector", "app.kubernetes.io/instance": "clickstack"}}).out,
		// The clickhouse addon's operator manages ClickHouse over the network.
		(#Fence & {_name: "clickstack-clickhouse", _pods: {"app.kubernetes.io/name": "clickhouse-server"}, _also: ["clickhouse"]}).out,
		for t in _teams for o in (#TeamView & {_t: t}).out {o},
		// The chart's MongoDB runs as the ServiceAccount the mongodb addon's operator names, which its chart makes only in
		// the operator's own namespace.
		{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: name: "mongodb-kubernetes-appdb"
		},
		{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: name: "mongodb-kubernetes-appdb"
			rules: [
				{apiGroups: [""], resources: ["secrets"], verbs: ["get"]},
				{apiGroups: [""], resources: ["pods"], verbs: ["patch", "delete", "get"]},
			]
		},
		{
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: name: "mongodb-kubernetes-appdb"
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "mongodb-kubernetes-appdb"}
			subjects: [{kind: "ServiceAccount", name: "mongodb-kubernetes-appdb", namespace: "{{ .Release.Namespace }}"}]
		},
		{
			apiVersion: "v1"
			kind:       "Secret"
			metadata: {
				name: _keys
				// Kept on uninstall by Helm and Argo CD; the vela installer keeps it by the keep-clickhouse-keys rule.
				annotations: {
					"helm.sh/resource-policy":         "keep"
					"argocd.argoproj.io/sync-options": "Delete=false"
				}
			}
		},
	]
}

// _keys is the Secret the ClickHouse operator keeps its keys in, filled in by the operator.
_keys: "clickstack-clickhouse-keys"

// The credentials Job runs in vela-system, where the Secrets are: it makes any that is missing with random passwords,
// waits for a key missing from one made by hand, then writes clickstack-values, the chart's passwords as values. On
// Argo CD it writes argo-values.yaml too, the chart's whole values with the passwords merged in. Named for what it
// writes, so a team added or a value changed runs it again.
_chartValues: {
	_values
	if parameter.values != _|_ if parameter.values.clickstack != _|_ {parameter.values.clickstack}
}
_credentialsEnv: [
	{name: "HOME", value: "/tmp"},
	{name: "SECRET", value: parameter.credentialsSecret},
	{name: "OWNER_EMAIL", value: parameter.ownerEmail},
	{name: "TEAMS", value: strings.Join(_teams, " ")},
	if parameter.installWith == "argo" {name: "CHART_VALUES", value: json.Marshal(_chartValues)},
]
_credentialsHash: strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(_credentialsEnv))), 0, 8)
_kubectl:         "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
_restricted: {
	allowPrivilegeEscalation: false
	readOnlyRootFilesystem:   true
	capabilities: drop: ["ALL"]
}

// #Job is a kubectl Job in vela-system, as the addon's own ServiceAccount.
#Job: {
	_name:    string
	_account: string
	_script:  string
	_env: [...{...}]
	out: {
		name: _name
		type: "task"
		properties: {
			// Pinned by digest: kubectl, curl and jq.
			image:   _kubectl
			restart: "OnFailure"
			cmd: ["sh", "-c", "set -eu\n" + _script]
			env: _env
		}
		traits: [{type: "service-account", properties: name: _account}, {
			type: "json-patch"
			properties: operations: [
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: _restricted},
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
			]
		}]
	}
}

_credentials: (#Job & {
	_name:    "clickstack-credentials-\(_credentialsHash)"
	_account: "clickstack-credentials"
	_env:     _credentialsEnv
	_script: """
		rand() { head -c 48 /dev/urandom | base64 | tr -d '/+=\\n' | cut -c1-24; }
		# ensure NAME EMAIL KEY...: makes the Secret NAME with random values when it is missing, and waits for any key
		# missing from one made by hand.
		ensure() {
			name=$1 email=$2
			shift 2
			while :; do
				if json=$(kubectl get secret "$name" -n vela-system -o json 2>/dev/null); then
					missing=
					for k in "$@"; do
						printf '%s' "$json" | jq -e --arg k "$k" '.data[$k] // empty' >/dev/null || missing="$missing $k"
					done
					[ -z "$missing" ] && return 0
					echo "vela-system/$name has no key:$missing. Add it, and the install goes ahead"
					sleep 10
					continue
				fi
				args=
				for k in "$@"; do
					case $k in
					owner-email) v=$email ;;
					# HyperDX asks for both cases, a number and one of its special characters.
					owner-password) v="$(rand)aA1-" ;;
					api-key) v=$(cat /proc/sys/kernel/random/uuid) ;;
					*) v=$(rand) ;;
					esac
					args="$args --from-literal=$k=$v"
				done
				# shellcheck disable=SC2086
				kubectl create secret generic "$name" -n vela-system $args --dry-run=client -o json |
					jq '.metadata.labels["addons.oam.dev/generated-by"] = "clickstack"' | kubectl create -f - >/dev/null
				echo "generated vela-system/$name; read it with kubectl get secret $name -n vela-system"
			done
		}
		get() { kubectl get secret "$1" -n vela-system -o json | jq -r --arg k "$2" '.data[$k] | @base64d'; }

		ensure "$SECRET" "$OWNER_EMAIL" api-key clickhouse-password clickhouse-app-password mongodb-password owner-email owner-password
		# HyperDX's session secret, kept stable across runs without a key of its own.
		session() { printf 'session:%s' "$(get "$1" mongodb-password)" | sha256sum | cut -c1-64; }
		values=$(jq -cn --arg a "$(get "$SECRET" api-key)" --arg c "$(get "$SECRET" clickhouse-password)" \\
			--arg p "$(get "$SECRET" clickhouse-app-password)" --arg m "$(get "$SECRET" mongodb-password)" --arg s "$(session "$SECRET")" \\
			'{clickstack: {secrets: {HYPERDX_API_KEY: $a, CLICKHOUSE_PASSWORD: $c, CLICKHOUSE_APP_PASSWORD: $p, MONGODB_PASSWORD: $m, EXPRESS_SESSION_SECRET: $s}}, kubevela: {teams: {}}}')
		for t in $TEAMS; do
			s=clickstack-team-$t
			ensure "$s" "owner@$t.clickstack.local" api-key clickhouse-password mongodb-password owner-email owner-password
			values=$(printf '%s' "$values" | jq -c --arg t "$t" --arg a "$(get "$s" api-key)" \\
				--arg c "$(get "$s" clickhouse-password)" --arg m "$(get "$s" mongodb-password)" --arg x "$(session "$s")" \\
				'.kubevela.teams[$t] = {apiKey: $a, clickhousePassword: $c, mongodbPassword: $m, sessionSecret: $x}')
		done
		set -- --from-literal=values.yaml="$values"
		if [ -n "${CHART_VALUES:-}" ]; then
			set -- "$@" --from-literal=argo-values.yaml="$(printf '%s' "$CHART_VALUES" | jq -c --argjson v "$values" '. * $v')"
		fi
		kubectl create secret generic clickstack-values -n vela-system "$@" --dry-run=client -o json |
			jq '.metadata.labels["addons.oam.dev/generated-by"] = "clickstack"' |
			kubectl apply --server-side --force-conflicts --field-manager=kubevela-addon -f - >/dev/null
		echo "wrote vela-system/clickstack-values"
		"""
}).out

// The Secrets the Jobs read and write, by name; create can't be narrowed to one.
_secretNames: [parameter.credentialsSecret, "clickstack-values", for t in _teams {"clickstack-team-\(t)"}]
_access: {
	name: "clickstack-access"
	type: "k8s-objects"
	properties: objects: [for a in ["clickstack-credentials", "clickstack-owner"] {
		apiVersion: "v1"
		kind:       "ServiceAccount"
		metadata: {name: a, namespace: "vela-system"}
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "Role"
		metadata: {name: "clickstack-credentials", namespace: "vela-system"}
		rules: [
			{apiGroups: [""], resources: ["secrets"], resourceNames: _secretNames, verbs: ["get", "update", "patch"]},
			{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
		]
	}, {
		apiVersion: "rbac.authorization.k8s.io/v1"
		kind:       "RoleBinding"
		metadata: {name: "clickstack-credentials", namespace: "vela-system"}
		roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: "clickstack-credentials"}
		subjects: [{kind: "ServiceAccount", name: "clickstack-credentials", namespace: "vela-system"}]
	}]
}
_credentials: dependsOn: [_access.name]

// An owner Job per HyperDX signs its owner up as soon as it answers, from the owner-email and owner-password keys, since
// whoever signs up first owns a HyperDX. One with an owner already is left as it is.
#Owner: {
	_t:      *"" | string
	_secret: string
	_url:    string
	out: (#Job & {
		_name: [if _t != "" {"clickstack-owner-\(_t)"}, "clickstack-owner"][0]
		_account: "clickstack-owner"
		_env: [
			{name: "HOME", value: "/tmp"},
			{name: "URL", value: _url},
			{name: "EMAIL", valueFrom: secretKeyRef: {name: _secret, key: "owner-email"}},
			{name: "PASSWORD", valueFrom: secretKeyRef: {name: _secret, key: "owner-password"}},
		]
		_script: """
			body=$(jq -cn --arg e "$EMAIL" --arg p "$PASSWORD" '{email: $e, password: $p, confirmPassword: $p}')
			while :; do
				if state=$(curl -fsS "$URL/api/installation" 2>/dev/null); then
					if printf '%s' "$state" | jq -e .isTeamExisting >/dev/null; then
						echo "$URL has its owner already"
						exit 0
					fi
					code=$(curl -sS -o /tmp/reply -w '%{http_code}' -H 'content-type: application/json' -d "$body" "$URL/api/register/password" || true)
					case $code in
					2* | 3*)
						echo "signed $EMAIL up as the owner of $URL"
						exit 0
						;;
					409)
						echo "$URL has its owner already"
						exit 0
						;;
					*) echo "sign-up at $URL answered $code: $(head -c 300 /tmp/reply)" ;;
					esac
				else
					echo "waiting for HyperDX at $URL"
				fi
				sleep 10
			done
			"""
	}).out
	out: dependsOn: [_access.name]
}

_owners: [
	(#Owner & {_secret: parameter.credentialsSecret, _url: "http://clickstack-app.\(_namespace).svc:3000"}).out,
	for t in _teams {(#Owner & {_t: t, _secret: "clickstack-team-\(t)", _url: "http://clickstack-team-\(t).\(_namespace).svc:3000"}).out},
]

// On Argo CD, which reads no Secret, the workflow writes the chart's values into its Application: the credentials Job
// first, then the values it wrote, read into the Application as it is applied, then the owners.
if parameter.chartInstall && parameter.installWith == "argo" {
	_install: deploySteps: [{
		name: "deploy-credentials"
		type: "deploy"
		properties: policies: ["clickstack-credentials"]
	}, {
		name: "read-values"
		type: "read-object"
		properties: {apiVersion: "v1", kind: "Secret", name: "clickstack-values", namespace: "vela-system"}
		outputs: [{
			name: "clickstack-values"
			valueFrom: """
				import "encoding/base64"
				"\\(base64.Decode(null, output.$returns.value.data["argo-values.yaml"]))"
				"""
		}]
	}, {
		name: "install"
		type: "apply-component"
		properties: component: _install.name
	}, {
		name: "deploy-owners"
		type: "deploy"
		properties: policies: ["clickstack-owners"]
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {
				c
				if parameter.installWith == "argo" if c.name == _install.name {
					// The chart's Argo CD Application, wherever the component holds it.
					let I = [for i, o in c.properties.objects if o.kind == "Application" {i}][0]
					inputs: [{from: "clickstack-values", parameterKey: "objects[\(I)].spec.source.helm.values"}]
				}
			},
			if _stack {_access},
			if _stack {_credentials},
			if _stack for o in _owners {o},
		]
		policies: [
			for p in _install.policies {p},
			if _stack && parameter.installWith == "argo" {
				name: "clickstack-credentials"
				type: "override"
				properties: selector: [_access.name, _credentials.name]
			},
			if _stack && parameter.installWith == "argo" {
				name: "clickstack-owners"
				type: "override"
				properties: selector: [for o in _owners {o.name}]
			},
			if _stack {
				name: "keep-clickhouse-keys"
				type: "garbage-collect"
				properties: rules: [{
					selector: {componentNames: [_install.name], resourceTypes: ["Secret"], resourceNames: [_keys]}
					strategy: "never"
				}]
			},
			{
				// Deleting a Job orphans its pods unless told otherwise.
				name: "clickstack-jobs-clean-up"
				type: "garbage-collect"
				properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
			},
		]
	}
}
