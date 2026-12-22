import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

cluster: {
	type:        "component"
	alias:       "MySQL"
	description: "A MySQL 8.4 run by the Percona Operator for MySQL: a primary and two standbys that take over when it is lost, one address in front of them, users and databases with a Secret each, and scheduled backups to any S3 store. Its volumes stay when it is deleted, and it can't be deleted until deletionProtection is off."
	attributes: {
		workload: {
			definition: {
				apiVersion: "ps.percona.com/v1"
				kind:       "PerconaServerMySQL"
			}
			type: "perconaservermysqls.ps.percona.com"
		}
		status: {
			// The operator reports no generation, so an instance or proxy count it hasn't taken up yet holds the health.
			healthPolicy: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$users: len(*$o.spec.users | []) == 0 || (*context.outputs["users-job"].status.succeeded | 0) > 0
				isHealth: (*$s.state | "") == "ready" && (*$s.mysql.ready | 0) == (*$o.spec.mysql.size | -1) && (*$s.haproxy.ready | 0) == (*$o.spec.proxy.haproxy.size | -1) && $users
				"""#
			customStatus: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$state: *$s.state | ""
				$error: [for c in *$s.conditions | [] if c.type == "Error" if c.status == "True" {[if (*c.message | "") != "" {c.message}, if (*c.reason | "") != "" {c.reason}, "unknown"][0]}]
				$crashed: [for c in *$s.conditions | [] if c.type == "Error" if c.status == "True" if (*c.reason | "") == "FullClusterCrashDetected" {c}]
				$users: *$o.spec.users | []
				$made: len($users) == 0 || (*context.outputs["users-job"].status.succeeded | 0) > 0
				$count: "\(*$s.mysql.ready | 0)/\(*$o.spec.mysql.size | 0) MySQL and \(*$s.haproxy.ready | 0)/\(*$o.spec.proxy.haproxy.size | 0) proxies ready"
				$name: *$o.metadata.name | ""
				message: [
					if (*$o.metadata.deletionTimestamp | "") != "" {"Deleting: the operator is shutting MySQL down"},
					if (*$o.spec.pause | false) {"Stopped (pause), as during a restore: \($count)"},
					if len($crashed) > 0 {"Every member stopped at once, and the operator is recovering the cluster: \($count). See the failover guide if this lasts"},
					if len($error) > 0 {"\($error[0]) (\($count))"},
					if $state == "" {"Waiting for the operator to deploy it"},
					if $state != "ready" {"\($state): \($count)"},
					if !$made {"\($count), making the users"},
					"\($count) at \($name)-haproxy.\(*$o.metadata.namespace | "").svc:3306",
				][0]
				"""#
			details: #"""
				$o: *context.output | {}
				$name: *$o.metadata.name | ""
				host: "\($name)-haproxy.\(*$o.metadata.namespace | "").svc"
				port: 3306
				readPort: [if (*$o.spec.mysql.size | 1) > 1 {3307}, 3306][0]
				$secrets: [for u in *$o.spec.users | [] {u.passwordSecretRef.name}]
				if len($secrets) == 1 {secrets: $secrets[0]}
				if len($secrets) == 2 {secrets: "\($secrets[0]), \($secrets[1])"}
				if len($secrets) > 2 {secrets: "\($secrets[0]), \($secrets[1]) and \(len($secrets)-2) more"}
				caSecret: *$o.spec.sslSecretName | "\($name)-ssl"
				if (*$o.status.mysql.version | "") != "" {version: $o.status.mysql.version}
				"""#
		}
	}
}

template: {
	// The images the Percona Operator for MySQL 1.3.0 is released with, which it is tested against together.
	let Images = {
		mysql: "8.4": "percona/percona-server:8.4.11-11.1"
		haproxy: "percona/haproxy:2.8.29-1"
		backup:  "percona/percona-xtrabackup:8.4.0-7.1"
		toolkit: "percona/percona-toolkit:3.7.2-1"
		metrics: "prom/mysqld-exporter:v0.21.0"
		// kubectl, pinned by digest.
		kubectl: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
	}
	let Registry = [if parameter.imageRegistry != _|_ {"\(parameter.imageRegistry)/"}, ""][0]
	let Users = *parameter.users | []

	// Each user, with the Secret its password and connection string are made in.
	let Logins = [for u in Users {
		name:     u.name
		database: u.databases[0]
		secret:   *u.secret | "\(context.name)-\(strings.Replace(strings.ToLower(u.name), "_", "-", -1))"
	}]
	let Host = "\(context.name)-haproxy.\(context.namespace).svc"
	let Internal = "\(context.name)-internal-custom-users"
	let Topology = {node: "kubernetes.io/hostname", zone: "topology.kubernetes.io/zone", none: "none"}[parameter.spread]

	// Group replication can't write to a table with no primary key, or outside InnoDB, and the operator can't bring a
	// cluster holding one back after every member has stopped. MySQL adds a hidden key to a table made without one, and
	// refuses the other engines. The user's lines follow, so theirs win.
	let Config = """
		[mysqld]
		sql_generate_invisible_primary_key=ON
		disabled_storage_engines="MyISAM,BLACKHOLE,FEDERATED,ARCHIVE,MEMORY"

		""" + [if parameter.configuration != _|_ {parameter.configuration}, ""][0]

	let Placement = {
		affinity: antiAffinityTopologyKey: Topology
		if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
		if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
	}

	output: {
		apiVersion: "ps.percona.com/v1"
		kind:       "PerconaServerMySQL"
		metadata: {
			name:      context.name
			namespace: context.namespace
			labels: "mysql.oam.dev/deletion-protection": "\(parameter.deletionProtection)"
			finalizers: [
				"percona.com/delete-mysql-pods-in-order",
				if parameter.deleteVolumes {"percona.com/delete-mysql-pvc"},
			]
		}
		spec: {
			crVersion: "1.3.0"
			// Fewer than three members can't outvote a lost one, and one proxy is one pod's restart away from an outage.
			unsafeFlags: {
				mysqlSize: parameter.instances < 3
				proxySize: parameter.proxies < 2
			}
			updateStrategy: "SmartUpdate"
			// The images are the Application's to change, never Percona's version service.
			upgradeOptions: apply: "disabled"
			// The volumes grow with storage.size, where their StorageClass allows it.
			storageScaling: enableVolumeScaling: true
			sslSecretName: "\(context.name)-ssl"
			tls: {
				// The names clients use, which the operator's own certificate leaves out.
				SANs: ["\(context.name)-haproxy", "\(context.name)-haproxy.\(context.namespace)", Host]
				if parameter.tls != _|_ {issuerConf: {group: "cert-manager.io", kind: parameter.tls.issuer.kind, name: parameter.tls.issuer.name}}
			}
			if len(Users) > 0 {
				users: [for i, u in Users {
					name: u.name
					dbs:  u.databases
					// Never left out: the operator's source and docs disagree on what no grants means.
					grants: u.grants
					passwordSecretRef: {name: Logins[i].secret, key: "password"}
				}]
			}
			mysql: {
				clusterType:  "group-replication"
				autoRecovery: true
				size:         parameter.instances
				image: [if parameter.image != _|_ {parameter.image}, "\(Registry)\(*Images.mysql[parameter.version] | Images.mysql["8.4"])"][0]
				resources:     parameter.resources
				configuration: Config
				volumeSpec: persistentVolumeClaim: {
					accessModes: ["ReadWriteOnce"]
					resources: requests: storage: parameter.storage.size
					if parameter.storage.class != _|_ {storageClassName: parameter.storage.class}
				}
				if parameter.instances > 1 {podDisruptionBudget: maxUnavailable: 1}
				Placement
				if parameter.monitoring {
					sidecars: [{
						name:  "metrics"
						image: "\(Registry)\(Images.metrics)"
						// TLS on the loopback also keeps the exporter's connection string whole where the password
						// holds a question mark, as the operator's can.
						args: ["--mysqld.address=127.0.0.1:3306", "--mysqld.username=monitor", "--tls.insecure-skip-verify", "--collect.perf_schema.replication_group_members", "--collect.perf_schema.replication_group_member_stats"]
						env: [{name: "MYSQLD_EXPORTER_PASSWORD", valueFrom: secretKeyRef: {name: "\(context.name)-secrets", key: "monitor"}}]
						ports: [{name: "metrics", containerPort: 9104, protocol: "TCP"}]
						resources: {requests: {cpu: "20m", memory: "32Mi"}, limits: memory: "128Mi"}
						// The image's user is a name, which Kubernetes can't check against runAsNonRoot: this is its number.
						securityContext: {runAsNonRoot: true, runAsUser: 65534, allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
					}]
				}
			}
			proxy: haproxy: {
				enabled: true
				size:    parameter.proxies
				image:   "\(Registry)\(Images.haproxy)"
				resources: requests: {cpu: "100m", memory: "128Mi"}
				if parameter.proxies > 1 {podDisruptionBudget: maxUnavailable: 1}
				Placement
			}
			orchestrator: enabled: false
			toolkit: image: "\(Registry)\(Images.toolkit)"
			backup: {
				// On with no store too, so the store can be added, or a backup restored, with no restart.
				enabled: true
				image:   "\(Registry)\(Images.backup)"
				pitr: enabled: false
				if parameter.backup != _|_ {
					let S = parameter.backup.s3
					storages: main: {
						type: "s3"
						s3: {
							bucket: S.bucket
							region: S.region
							if S.endpoint != _|_ {endpointUrl: S.endpoint}
							if S.prefix != _|_ {prefix: S.prefix}
							credentialsSecret: S.credentials.secret
						}
						verifyTLS: true
					}
					if parameter.backup.schedule != _|_ {
						schedule: [{name: "scheduled", schedule: parameter.backup.schedule, keep: parameter.backup.keep, storageName: "main", type: "full"}]
					}
				}
			}
		}
	}

	if parameter.isolation {
		let OperatorNS = {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.operatorNamespace}
		// The operator's pods of this namespace: MySQL's, the proxies', and its backup and restore Jobs'.
		let Own = {podSelector: matchLabels: "app.kubernetes.io/managed-by": "percona-server-mysql-operator"}
		outputs: {
			// Clients reach the proxies, on MySQL's ports, from this namespace and those it is shared with.
			"network-policy-proxy": {
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: {name: "\(context.name)-proxy", namespace: context.namespace}
				spec: {
					podSelector: matchLabels: {"app.kubernetes.io/instance": context.name, "app.kubernetes.io/component": "proxy", "app.kubernetes.io/managed-by": "percona-server-mysql-operator"}
					policyTypes: ["Ingress"]
					ingress: [{
						ports: [{port: 3306, protocol: "TCP"}, {port: 3307, protocol: "TCP"}]
						from: [{podSelector: {}}, if parameter.shareWith != _|_ for n in parameter.shareWith {namespaceSelector: matchLabels: "kubernetes.io/metadata.name": n}]
					}, {from: [Own, OperatorNS]}]
				}
			}
			// MySQL itself takes only the operator, its proxies and its Jobs, and a metrics scrape.
			"network-policy-mysql": {
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: {name: "\(context.name)-mysql", namespace: context.namespace}
				spec: {
					podSelector: matchLabels: {"app.kubernetes.io/instance": context.name, "app.kubernetes.io/component": "database", "app.kubernetes.io/managed-by": "percona-server-mysql-operator"}
					policyTypes: ["Ingress"]
					ingress: [{from: [Own, OperatorNS]}, if parameter.monitoring {
						ports: [{port: 9104, protocol: "TCP"}]
						from: [{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.monitoringNamespace}]
					}]
				}
			}
		}
	}

	if parameter.monitoring {
		outputs: "pod-monitor": {
			apiVersion: "monitoring.coreos.com/v1"
			kind:       "PodMonitor"
			metadata: {name: context.name, namespace: context.namespace}
			spec: {
				selector: matchLabels: {"app.kubernetes.io/instance": context.name, "app.kubernetes.io/component": "database", "app.kubernetes.io/managed-by": "percona-server-mysql-operator"}
				podMetricsEndpoints: [{port: "metrics"}]
			}
		}
	}

	// A Job in the cluster's namespace makes each user's Secret, once, so no password passes through the Application.
	// It then waits until the operator has made every user in MySQL, which the cluster's own status doesn't say.
	if len(Logins) > 0 {
		let SA = "\(context.name)-users"
		let Script = """
			set -eu
			K="kubectl -n $POD_NAMESPACE"
			make() {
				if $K get secret "$1" -o name >/dev/null 2>&1; then
					echo "kept: $1"
					return
				fi
				d=$(mktemp -d)
				printf %s "$2" >"$d/username"
				printf %s "$3" >"$d/database"
				printf %s "$HOST" >"$d/host"
				printf %s 3306 >"$d/port"
				head -c 1024 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 32 >"$d/password"
				printf 'mysql://%s:%s@%s:3306/%s' "$2" "$(cat "$d/password")" "$HOST" "$3" >"$d/uri"
				$K create secret generic "$1" --from-file="$d" >/dev/null
				rm -rf "$d"
				echo "made: $1"
			}
			ready() {
				until $K get secret "$INTERNAL" -o go-template='{{range $k, $v := .data}}{{$k}}{{"\\n"}}{{end}}' 2>/dev/null | grep -qxF "$1"; do
					sleep 3
				done
				echo "in MySQL: $1"
			}

			""" + strings.Join([for l in Logins {"make \(l.secret) \(l.name) \(l.database)"}, for l in Logins {"ready \(l.name)"}], "\n")
		let Job = {
			apiVersion: "batch/v1"
			kind:       "Job"
			metadata: {
				namespace: context.namespace
				// Kubernetes orphans a Job's pods when it is deleted with no propagation given; this takes them with it.
				finalizers: ["foregroundDeletion"]
			}
			spec: {
				// A Job past its backoffLimit stays failed under the same name, so the cluster would wait for good.
				backoffLimit: 1000
				template: spec: {
					serviceAccountName: SA
					restartPolicy:      "OnFailure"
					securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
					if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
					if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
					containers: [{
						name:  "users"
						image: "\(Registry)\(Images.kubectl)"
						command: ["sh", "-c", Script]
						env: [
							{name: "HOME", value: "/tmp"},
							{name: "TMPDIR", value: "/tmp"},
							{name: "POD_NAMESPACE", valueFrom: fieldRef: fieldPath: "metadata.namespace"},
							{name: "HOST", value: Host},
							{name: "INTERNAL", value: Internal},
						]
						securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
						volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
					}]
					volumes: [{name: "tmp", emptyDir: medium: "Memory"}]
				}
			}
		}

		// A Job's pod template can't change, so other users are another Job.
		let Hash = strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Job))), 0, 10)
		outputs: {
			"users-job": Job & {metadata: name: "\(context.name)-users-\(Hash)"}
			"users-account": {
				apiVersion: "v1"
				kind:       "ServiceAccount"
				metadata: {name: SA, namespace: context.namespace}
			}
			// RBAC can't narrow create to a name, so the Job may create any Secret here; it reads only its own, and the
			// operator's record of the users it has made.
			"users-role": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: {name: SA, namespace: context.namespace}
				rules: [
					{apiGroups: [""], resources: ["secrets"], verbs: ["create"]},
					{apiGroups: [""], resources: ["secrets"], resourceNames: [for l in Logins {l.secret}, Internal], verbs: ["get"]},
				]
			}
			"users-binding": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: {name: SA, namespace: context.namespace}
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: SA}
				subjects: [{kind: "ServiceAccount", name: SA, namespace: context.namespace}]
			}
		}
	}

	let System = ["root", "operator", "monitor", "xtrabackup", "replication", "orchestrator", "heartbeat", "clusterset", "configurator", "pmmservertoken"]
	// Secrets the operator keeps for the cluster itself.
	let Taken = ["\(context.name)-secrets", "\(context.name)-ssl", "\(context.name)-ca-cert", "\(context.name)-vault", "\(context.name)-psuser-root", "\(context.name)-mysql", "\(context.name)-haproxy", "internal-\(context.name)", Internal]
	errs: [
		if Images.mysql[parameter.version] == _|_ {"version \(parameter.version) isn't one this addon runs: 8.4 is the only one so far"},
		if len(context.name) > 22 {"\(context.name) is \(len(context.name)) characters, and the operator takes a cluster name of 22 at most: name the component something shorter"},
		if context.name !~ "^[a-z]([-a-z0-9]*[a-z0-9])?$" {"\(context.name) can't name a cluster: start with a letter, and use small letters, digits and dashes"},
		for u in Users for s in System if strings.ToLower(u.name) == s {"users: \(u.name) is one of the operator's own accounts: name another user"},
		for i, u in Users for j, o in Users if j > i if o.name == u.name {"users: \(u.name) is listed twice: give one entry all its databases"},
		for l in Logins for t in Taken if l.secret == t {"users: \(l.name)'s Secret would be \(l.secret), which the operator keeps for the cluster itself: name another in secret"},
		for i, a in Logins for j, b in Logins if j > i if a.name != b.name if a.secret == b.secret {"users: \(a.name) and \(b.name) would share Secret \(a.secret): name one of their own in secret"},
		if !parameter.isolation if parameter.shareWith != _|_ {"shareWith opens the isolation policy to more namespaces, and with isolation off every namespace reaches it already: leave shareWith out, or turn isolation on"},
	]

	parameter: {
		// +usage=Members of the cluster: one primary, the rest standbys that hold every write and take over when it is lost. 1 runs MySQL with no standby: a lost pod or node is an outage until it is back
		// +ui:label=Instances
		// +ui:optionLabel=1:1 (no failover)
		instances: 1 | *3 | 5 | 7
		// +usage=MySQL release line, on the Percona Server patch this addon release pins. 8.4 is the only one so far
		// +ui:label=MySQL Version
		version: *"8.4" | string
		// +usage=Users the operator makes, each with its databases and a Secret holding its username, password, host, port, database and uri, the whole connection string. A user taken off the list stays in MySQL, and so does a grant
		// +ui:label=Users
		// +ui:rowKey=name
		users?: [...{
			// +usage=Name the application signs in with. Not one of the operator's own accounts, such as root or monitor
			// +ui:label=Name
			// +ui:placeholder=shop
			name: =~"^[A-Za-z][A-Za-z0-9_]{0,31}$"
			// +usage=Databases it may use, made if they don't exist. The first is the one in its uri
			// +ui:label=Databases
			// +ui:placeholder=shop
			databases: [...=~"^[A-Za-z0-9_]{1,64}$"] & [_, ...]
			// +usage=Privileges on those databases, such as SELECT and INSERT. Default: ALL
			// +ui:label=Grants
			grants: *["ALL"] | [...=~"^[A-Za-z][A-Za-z ]*$"] & [_, ...]
			// +usage=The Secret its password is made in, or one of yours to use as it is, holding the password under password. Default: the cluster's name, a dash, and the user's
			// +ui:advanced
			// +ui:label=Secret
			secret?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}]
		// +usage=Each member's volume, which holds a full copy of the data
		// +ui:label=Storage
		storage: {
			// +usage=Size of each volume. It can grow later where the storage class allows it, never shrink
			// +ui:label=Size
			// +ui:type=Memory
			size: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass of the volumes. Default: the cluster's default class
			// +ui:label=Storage Class
			class?: string
		}
		// +usage=CPU and memory of each member. The operator sizes MySQL's buffer pool and connection limit from the memory
		// +ui:label=Resources
		resources: {
			// +usage=What each member is guaranteed
			// +ui:label=Requests
			requests: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu: *"600m" | (string & =~"^[0-9]+(\\.[0-9]+)?m?$") | (number & >=0)
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi
				// +ui:label=Memory
				// +ui:type=Memory
				memory: *"2Gi" | (string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$")
			}
			// +usage=The most each member may use
			// +ui:label=Limits
			limits?: {
				// +usage=CPU, in cores (0.5) or millicores (500m)
				// +ui:label=CPU
				// +ui:type=CPU
				cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
				// +usage=Memory, in bytes or with a suffix such as Mi or Gi. MySQL is killed when it passes this
				// +ui:label=Memory
				// +ui:type=Memory
				memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			}
		}
		// +usage=Where backups go, and when. A restore brings back the last backup, so what was written since is lost
		// +ui:label=Backup
		backup?: {
			// +usage=The bucket, in any S3-compatible store
			// +ui:label=S3 Bucket
			s3: {
				// +usage=Name of the bucket, which must exist
				// +ui:label=Bucket
				bucket: =~"^[a-z0-9][-a-z0-9.]{1,61}[a-z0-9]$"
				// +usage=The store's URL, for one that isn't AWS
				// +ui:label=Endpoint
				// +ui:placeholder=https://s3.example.com
				endpoint?: =~"^https?://[^\\s]+$"
				// +usage=Region of the bucket
				// +ui:label=Region
				region: *"us-east-1" | string
				// +usage=Folder in the bucket to keep the backups in
				// +ui:label=Prefix
				prefix?: =~"^[^/\\s]+(/[^/\\s]+)*$"
				// +usage=The store's access key, from a Secret in the Application's namespace
				// +ui:label=Credentials
				credentials: {
					// +usage=Name of the Secret, with the keys AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY
					// +ui:label=Secret
					secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				}
			}
			// +usage=When to take a backup, as a cron line in UTC. Default: none, so only the backup step takes them
			// +ui:label=Schedule
			// +ui:type=Cron
			// +ui:placeholder=0 2 * * *
			schedule?: =~"^\\S+( \\S+){4}$"
			// +usage=Scheduled backups to keep: an older one is deleted, with its data in the bucket. The backup step's are never deleted
			// +ui:label=Keep
			keep: *7 | int & >=1
		}
		// +usage=Which pods may connect: only those in the Application's own namespace and in shareWith, and only through the proxies. Off, any pod in the cluster can
		// +ui:label=Isolation
		isolation: *true | bool
		// +usage=More namespaces whose pods may connect
		// +ui:label=Share With
		// +ui:showWhen=isolation
		shareWith?: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
		// +usage=Refuse deleting the cluster, through the addon's admission policy. Turn it off, and apply that on its own, before deleting it
		// +ui:label=Deletion Protection
		deletionProtection: *true | bool
		// +usage=Delete the volumes, and the operator's own passwords for the cluster, when the cluster is deleted. Off, both stay, and a cluster of the same name takes them up. Its backups can't be restored without those passwords
		// +ui:label=Delete Volumes
		deleteVolumes: *false | bool
		// +usage=Metrics from an exporter beside each member, and a PodMonitor for the prometheus addon's Prometheus
		// +ui:label=Monitoring
		// +ui:requiresAddon=prometheus
		monitoring: *false | bool
		// +usage=The namespace Prometheus scrapes from. Default: monitoring, the prometheus addon's
		// +ui:advanced
		// +ui:label=Monitoring Namespace
		// +ui:showWhen=monitoring
		monitoringNamespace: *"monitoring" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Serve a certificate from a cert-manager issuer in place of the operator's self-signed one. Connections are encrypted either way
		// +ui:label=TLS
		// +ui:requiresAddon=cert-manager
		tls?: {
			// +usage=The issuer that signs it
			// +ui:label=Issuer
			issuer: {
				// +usage=Name of the issuer
				// +ui:label=Name
				name: string
				// +usage=ClusterIssuer, or an Issuer in the Application's namespace
				// +ui:label=Kind
				kind: *"ClusterIssuer" | "Issuer"
			}
		}
		// +usage=How far apart the members run, and the proxies: each on a node or in a zone of its own. With fewer nodes or zones than members, the rest wait unscheduled. none lets them share a node
		// +ui:label=Spread
		// +ui:optionLabel=node:A node each
		// +ui:optionLabel=zone:A zone each
		// +ui:optionLabel=none:Anywhere
		spread: *"node" | "zone" | "none"
		// +usage=Proxies in front of MySQL, which send writes to whichever member is the primary
		// +ui:advanced
		// +ui:label=Proxies
		proxies: *2 | int & >=1 & <=9
		// +usage=Lines for MySQL's my.cnf, under [mysqld], such as max_connections=500. A change restarts the members one at a time
		// +ui:advanced
		// +ui:label=Configuration
		// +ui:type=TextArea
		configuration?: string
		// +usage=A Percona Server 8.4 image of your own, in place of the one the addon release pins
		// +ui:advanced
		// +ui:label=Image
		// +ui:placeholder=registry.example.com/percona/percona-server:8.4.11-11.1
		image?: string
		// +usage=Registry to pull every image from in place of Docker Hub. Each keeps its path under it, such as percona/percona-server
		// +ui:advanced
		// +ui:label=Image Registry
		// +ui:placeholder=registry.example.com
		imageRegistry?: =~"^[^/\\s]+(/[^/\\s]+)*$"
		// +usage=The namespace the operator runs in, which the isolation policy lets in. Default: mysql-system, the addon's
		// +ui:advanced
		// +ui:label=Operator Namespace
		// +ui:showWhen=isolation
		operatorNamespace: *"mysql-system" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Run the members and proxies only on nodes with these labels
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the members and proxies tolerate, so they can run on nodes kept for databases
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key; leave empty with operator Exists to tolerate every taint
			key?: string
			// +usage=Equal matches the taint's value; Exists matches any value
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			value?: string
			// +usage=Taint effect to tolerate; leave empty for every effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
	}
}
