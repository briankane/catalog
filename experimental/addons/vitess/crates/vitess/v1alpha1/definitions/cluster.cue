import "strings"

cluster: {
	type:        "component"
	alias:       "Vitess Cluster"
	description: "A Vitess cluster: sharded, MySQL-compatible keyspaces behind vtgate, a stable Service named for the component on port 3306, and NetworkPolicies keeping its unauthenticated internals to itself. It is protected from deletion until deletionProtection is turned off, as deleting it deletes every tablet volume."
	attributes: {
		workload: {
			definition: {
				apiVersion: "planetscale.com/v2"
				kind:       "VitessCluster"
			}
			type: "vitessclusters.planetscale.com"
		}
		status: {
			healthPolicy: #"""
				$o: *context.output | {}
				$s: *$o.status | {}
				$gen: *$o.metadata.generation | 0
				$seen: *$s.observedGeneration | 0
				$cells: *$s.cells | {}
				$ks: *$s.keyspaces | {}
				$want: [for k in *$o.spec.keyspaces | [] {k.name}]
				$short: [for n in $want if $ks[n] == _|_ {n}, for n in $want if $ks[n] != _|_ if (*$ks[n].desiredShards | 0) == 0 || (*$ks[n].readyShards | 0) < (*$ks[n].desiredShards | 0) || (*$ks[n].readyTablets | 0) < (*$ks[n].desiredTablets | 0) {n}]
				// Under Immediate, a tablet still on the old spec is about to restart, so steps wait for the roll to end.
				$rolling: [for n in $want if (*$o.spec.updateStrategy.type | "Immediate") == "Immediate" if $ks[n] != _|_ if (*$ks[n].updatedTablets | 0) < (*$ks[n].desiredTablets | 0) {n}]
				$down: [for n, c in $cells if (*c.gatewayAvailable | "") != "True" {n}]
				$orphans: len(*$s.orphanedKeyspaces | {}) + len(*$s.orphanedCells | {})
				isHealth: $seen >= $gen && len($cells) > 0 && len($down) == 0 && len($short) == 0 && len($rolling) == 0 && $orphans == 0
				"""#
			customStatus: #"""
				import "strings"

				$o: *context.output | {}
				$s: *$o.status | {}
				$a: *$o.metadata.annotations | {}
				$gen: *$o.metadata.generation | 0
				$seen: *$s.observedGeneration | 0
				$cells: *$s.cells | {}
				$ks: *$s.keyspaces | {}
				$want: [for k in *$o.spec.keyspaces | [] {k.name}]
				$line: {
					for n in $want {
						(n): [
							if $ks[n] == _|_ {"\(n) not deployed yet"},
							"\(n) \(*$ks[n].readyShards | 0)/\(*$ks[n].desiredShards | 0) shards, \(*$ks[n].readyTablets | 0)/\(*$ks[n].desiredTablets | 0) tablets",
						][0]
					}
				}
				$short: [for n in $want if $ks[n] == _|_ {n}, for n in $want if $ks[n] != _|_ if (*$ks[n].desiredShards | 0) == 0 || (*$ks[n].readyShards | 0) < (*$ks[n].desiredShards | 0) || (*$ks[n].readyTablets | 0) < (*$ks[n].desiredTablets | 0) {n}]
				// Under Immediate, a tablet still on the old spec is about to restart, so steps wait for the roll to end.
				$rolling: [for n in $want if (*$o.spec.updateStrategy.type | "Immediate") == "Immediate" if $ks[n] != _|_ if (*$ks[n].updatedTablets | 0) < (*$ks[n].desiredTablets | 0) {n}]
				$down: [for n, c in $cells if (*c.gatewayAvailable | "") != "True" {n}]
				$orphanKs: [for n, x in *$s.orphanedKeyspaces | {} {"keyspace \(n) is out of keyspaces but still running: \([if x.message != _|_ {x.message}, if x.reason != _|_ {x.reason}, "scale its tablets to 0 first"][0])"}]
				$orphanCells: [for n, x in *$s.orphanedCells | {} {"cell \(n) is out of cells but still running: \([if x.message != _|_ {x.message}, if x.reason != _|_ {x.reason}, "take its keyspaces out of it first"][0])"}]
				$pending: [for n in $want if $ks[n] != _|_ if (*$ks[n].pendingChanges | "") != "" {"\(n) has changes waiting to roll out: \($ks[n].pendingChanges)"}]
				$warn: [if (*$a["vitess.oam.dev/passwordless"] | "") == "true" {"Warning: vtgate lets anyone in with no password (allowPasswordless). "}, ""][0]
				$summary: strings.Join([for n in $want {$line[n]}], "; ")
				message: $warn + [
					if (*$o.metadata.deletionTimestamp | "") != "" {"Deleting: the operator is removing the cluster, its tablets and their volumes"},
					if $seen < $gen {"Waiting for the operator to take up the cluster's spec (generation \($gen))"},
					if len($cells) == 0 {"Waiting for the operator to deploy the cells"},
					if len($down) > 0 {"vtgate isn't available yet in cell \($down[0])"},
					if len($short) > 0 {"Waiting for keyspace \($line[$short[0]])"},
					if len($rolling) > 0 {"Rolling out keyspace \($rolling[0]): \(*$ks[$rolling[0]].updatedTablets | 0)/\($ks[$rolling[0]].desiredTablets) tablets updated"},
					if len($orphanKs) > 0 {$orphanKs[0]},
					if len($orphanCells) > 0 {$orphanCells[0]},
					if len($pending) > 0 {"\($summary); vtgate ready. \($pending[0])"},
					if len($want) == 0 {"vtgate ready; no keyspaces yet"},
					"\($summary); vtgate ready",
				][0]
				"""#
			details: #"""
				import "strings"

				$o: *context.output | {}
				$s: *$o.status | {}
				$cells: *$o.spec.cells | []
				$gw: *$cells[0].gateway | {}
				host: "\(*$o.metadata.name | "").\(*$o.metadata.namespace | "").svc"
				port: 3306
				usersSecret: *$gw.authentication.static.secret.name | ""
				keyspaces: strings.Join([for k in *$o.spec.keyspaces | [] {k.name}], ",")
				vtctld: *$s.vitessDashboard.serviceName | ""
				tls: $gw.secureTransport != _|_
				"""#
		}
	}
}

template: {
	let InitScript = #"""
		# This file is executed immediately after mysql_install_db,
		# to initialize a fresh data directory.

		###############################################################################
		# Equivalent of mysql_secure_installation
		###############################################################################
		# We need to ensure that super_read_only is disabled so that we can execute
		# these commands. Note that disabling it does NOT disable read_only.
		# We save the current value so that we only re-enable it at the end if it was
		# enabled before.
		SET @original_super_read_only=IF(@@global.super_read_only=1, 'ON', 'OFF');
		SET GLOBAL super_read_only='OFF';

		# Changes during the init db should not make it to the binlog.
		# They could potentially create errant transactions on replicas.
		SET sql_log_bin = 0;
		# Remove anonymous users & disable remote root access (only allow UNIX socket).
		DROP USER IF EXISTS ''@'%', ''@'localhost', 'root'@'%';

		# Remove test database.
		DROP DATABASE IF EXISTS test;

		###############################################################################
		# Vitess defaults
		###############################################################################

		# Admin user with all privileges.
		CREATE USER 'vt_dba'@'localhost';
		GRANT ALL ON *.* TO 'vt_dba'@'localhost';
		GRANT GRANT OPTION ON *.* TO 'vt_dba'@'localhost';
		GRANT PROXY ON ''@'' TO 'vt_dba'@'localhost' WITH GRANT OPTION;

		# User for app traffic, with global read-write access.
		CREATE USER 'vt_app'@'localhost';
		GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, DROP, RELOAD, PROCESS, FILE,
		  REFERENCES, INDEX, ALTER, SHOW DATABASES, CREATE TEMPORARY TABLES,
		  LOCK TABLES, EXECUTE, REPLICATION CLIENT, CREATE VIEW,
		  SHOW VIEW, CREATE ROUTINE, ALTER ROUTINE, CREATE USER, EVENT, TRIGGER
		  ON *.* TO 'vt_app'@'localhost';

		# User for app debug traffic, with global read access.
		CREATE USER 'vt_appdebug'@'localhost';
		GRANT SELECT, SHOW DATABASES, PROCESS ON *.* TO 'vt_appdebug'@'localhost';

		# User for administrative operations that need to be executed as non-SUPER.
		# Same permissions as vt_app here.
		CREATE USER 'vt_allprivs'@'localhost';
		GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, DROP, RELOAD, PROCESS, FILE,
		  REFERENCES, INDEX, ALTER, SHOW DATABASES, CREATE TEMPORARY TABLES,
		  LOCK TABLES, EXECUTE, REPLICATION SLAVE, REPLICATION CLIENT, CREATE VIEW,
		  SHOW VIEW, CREATE ROUTINE, ALTER ROUTINE, CREATE USER, EVENT, TRIGGER
		  ON *.* TO 'vt_allprivs'@'localhost';

		# User for slave replication connections.
		CREATE USER 'vt_repl'@'%';
		GRANT REPLICATION SLAVE ON *.* TO 'vt_repl'@'%';

		# User for Vitess VReplication (base vstreamers and vplayer).
		CREATE USER 'vt_filtered'@'localhost';
		GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, DROP, RELOAD, PROCESS, FILE,
		  REFERENCES, INDEX, ALTER, SHOW DATABASES, CREATE TEMPORARY TABLES,
		  LOCK TABLES, EXECUTE, REPLICATION SLAVE, REPLICATION CLIENT, CREATE VIEW,
		  SHOW VIEW, CREATE ROUTINE, ALTER ROUTINE, CREATE USER, EVENT, TRIGGER
		  ON *.* TO 'vt_filtered'@'localhost';

		# User for general MySQL monitoring.
		CREATE USER 'vt_monitoring'@'localhost';
		GRANT SELECT, PROCESS, SUPER, REPLICATION CLIENT, RELOAD
		ON *.* TO 'vt_monitoring'@'localhost';
		GRANT SELECT, UPDATE, DELETE, DROP
		ON performance_schema.* TO 'vt_monitoring'@'localhost';

		# We need to set super_read_only back to what it was before
		SET GLOBAL super_read_only=IFNULL(@original_super_read_only, 'ON');
		"""#

	// The Vitess release each major runs, as the addon's operator versions pair them.
	let Releases = {
		"24": "v24.0.6"
		"23": "v23.0.9"
	}
	let Tag = Releases[parameter.version]
	// Operator 2.16 configures mysqld-exporter through DATA_SOURCE_NAME, which exporters from 0.15 ignore; 2.17's
	// my.cnf works with either, so a 23 cluster keeps 0.14 through the operator upgrade and 24 moves to 0.18.
	let Exporter = {"24": "v0.18.0", "23": "v0.14.0"}[parameter.version]
	let R = [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/") + "/"}, ""][0]
	let Lite = "\(R)vitess/lite:\(Tag)"
	let MysqlFlavour = {"8.4": "mysql84", "8.0": "mysql80"}
	let Prepared = parameter.mysql == "8.0" && parameter.prepareMySQL84
	let Passwordless = parameter.users == _|_ && parameter.allowPasswordless
	let Annotations = {
		if Prepared {"vitess.oam.dev/mysql-84-prepared": "true"}
		if Passwordless {"vitess.oam.dev/passwordless": "true"}

		// The keyspace trait reads this, to give its tablets an exporter too.
		if parameter.monitoring {"vitess.oam.dev/monitoring": "true"}
	}
	let GateFlags = {
		if Passwordless {"mysql-auth-server-impl": "none"}
		TopoFlags
	}
	let InitDB = "\(context.name)-init-db"
	let Backup = "\(context.name)-vitess-backup"
	let TLS = [
		if parameter.tls != _|_ if parameter.tls.issuer != _|_ {"\(context.name)-vtgate-tls"},
		if parameter.tls != _|_ if parameter.tls.secret != _|_ {parameter.tls.secret.name},
		"",
	][0]

	// Pod placement, on every pod the operator makes for the cluster.
	let Placement = {
		if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
		if parameter.affinity != _|_ {affinity: parameter.affinity}
	}

	// An external lockserver's client certificate, mounted into every Vitess pod with the flags that read it.
	let TopoTLS = [if parameter.externalLockserver != _|_ if parameter.externalLockserver.tls != _|_ {parameter.externalLockserver.tls.secret}, ""][0]
	let Topo = {
		if TopoTLS != "" {
			extraVolumes: [{name: "topo-tls", secret: secretName: TopoTLS}]
			extraVolumeMounts: [{name: "topo-tls", mountPath: "/vt/topo-tls", readOnly: true}]
		}
	}
	let TopoFlags = {
		if TopoTLS != "" {
			"topo-etcd-tls-ca":   "/vt/topo-tls/ca.crt"
			"topo-etcd-tls-cert": "/vt/topo-tls/tls.crt"
			"topo-etcd-tls-key":  "/vt/topo-tls/tls.key"
		}
	}

	let Cells = [for c in parameter.cells {c.name}]
	let Keyspace = {
		k: _
		let Pool = {
			cell:  string
			type:  string
			count: int
			out: {
				"cell":   cell
				"type":   type
				replicas: count
				vttablet: {
					extraFlags: {"db-charset": "utf8mb4", TopoFlags}
					resources: [if k.resources != _|_ if k.resources.vttablet != _|_ {k.resources.vttablet}, {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "256Mi"}][0]
				}
				mysqld: {
					resources: [if k.resources != _|_ if k.resources.mysqld != _|_ {k.resources.mysqld}, {requests: {cpu: "100m", memory: "512Mi"}, limits: memory: "1Gi"}][0]
					if Prepared {configOverrides: "innodb_fast_shutdown=0"}
				}
				if parameter.monitoring {mysqldExporter: resources: {requests: {cpu: "10m", memory: "32Mi"}, limits: memory: "128Mi"}}
				dataVolumeClaimTemplate: {
					accessModes: ["ReadWriteOnce"]
					resources: requests: storage: k.storage.size
					if k.storage.class != _|_ {storageClassName: k.storage.class}
				}
				Placement
				Topo
			}
		}
		let Template = {
			databaseInitScriptSecret: {name: InitDB, key: "init_db.sql"}
			tabletPools: [
				for c in Cells {(Pool & {cell: c, type: "replica", count: k.tablets.replicas}).out},
				if k.tablets.rdonly > 0 for c in Cells {(Pool & {cell: c, type: "rdonly", count: k.tablets.rdonly}).out},
			]
		}
		out: {
			name:             k.name
			durabilityPolicy: k.durability
			// A keyspace taken out of keyspaces stays until its tablets have been scaled to 0.
			turndownPolicy: "RequireIdle"
			if k.databaseName != _|_ {databaseName: k.databaseName}
			vitessOrchestrator: {
				resources: {requests: {cpu: "50m", memory: "128Mi"}, limits: memory: "128Mi"}
				if len(TopoFlags) > 0 {extraFlags: TopoFlags}
				Placement
				Topo
			}
			partitionings: [
				{equal: {parts: k.shards, shardTemplate: Template}},
				if k.reshardTo != _|_ {equal: {parts: k.reshardTo, shardTemplate: Template}},
			]
		}
	}

	output: {
		apiVersion: "planetscale.com/v2"
		kind:       "VitessCluster"
		metadata: {
			name: context.name
			labels: "vitess.oam.dev/deletion-protection": "\(parameter.deletionProtection)"
			if len(Annotations) > 0 {annotations: Annotations}
		}
		spec: {
			images: {
				vtctld:   Lite
				vtgate:   Lite
				vttablet: Lite
				vtbackup: Lite
				vtorc:    Lite
				vtadmin:  "\(R)vitess/vtadmin:\(Tag)"
				mysqld: mysql80Compatible: "\(R)vitess/lite:\(Tag)-\(MysqlFlavour[parameter.mysql])"
				mysqldExporter: "\(R)prom/mysqld-exporter:\(Exporter)"
			}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for n in parameter.imagePullSecrets {name: n}]}
			updateStrategy: type: parameter.updateStrategy
			if parameter.externalLockserver != _|_ {
				globalLockserver: external: {
					implementation: parameter.externalLockserver.implementation
					address:        parameter.externalLockserver.address
					rootPath:       parameter.externalLockserver.rootPath
				}
			}
			if parameter.externalLockserver == _|_ {
				globalLockserver: etcd: {
					if R != "" {image: "\(R)coreos/etcd:v3.5.17"}
					resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "256Mi"}
					Placement
				}
			}
			cells: [for c in parameter.cells {
				name: c.name
				if c.zone != _|_ {zone: c.zone}
				gateway: {
					replicas: parameter.gateway.replicas
					resources: [if parameter.gateway.resources != _|_ {parameter.gateway.resources}, {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "256Mi"}][0]
					if parameter.users != _|_ {
						authentication: static: secret: {name: parameter.users.secret, key: parameter.users.key}
					}
					if TLS != "" {
						secureTransport: {
							required: parameter.requireTLS
							tls: {
								certSecret: {name: TLS, key: "tls.crt"}
								keySecret: {name: TLS, key: "tls.key"}
							}
						}
					}
					if len(GateFlags) > 0 {extraFlags: GateFlags}
					Placement
					Topo
				}
			}]
			vitessDashboard: {
				cells: Cells
				// vtctld's own web UI changes nothing: changes go through the crate's steps.
				extraFlags: {"security-policy": "read-only", TopoFlags}
				replicas: 1
				resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "128Mi"}
				Placement
				Topo
			}
			if parameter.vtadmin != _|_ {
				vtadmin: {
					cells: Cells
					if parameter.vtadmin.rbac != _|_ {rbac: {name: parameter.vtadmin.rbac.secret, key: parameter.vtadmin.rbac.key}}
					readOnly: parameter.vtadmin.readOnly
					apiAddresses: [parameter.vtadmin.apiAddress]
					replicas: 1
					apiResources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "128Mi"}
					webResources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "128Mi"}
				}
			}
			if parameter.backup != _|_ {
				backup: {
					engine: parameter.backup.engine
					subcontroller: serviceAccountName: Backup
					locations: [{
						if parameter.backup.location.s3 != _|_ {
							let S = parameter.backup.location.s3
							s3: {
								bucket:         S.bucket
								region:         S.region
								forcePathStyle: S.pathStyle
								if S.endpoint != _|_ {endpoint: S.endpoint}
								if S.prefix != _|_ {keyPrefix: S.prefix}
								authSecret: {name: S.credentials.secret, key: S.credentials.key}
							}
						}
						if parameter.backup.location.volume != _|_ {
							volume: persistentVolumeClaim: claimName: parameter.backup.location.volume.claim
						}
					}]
					if parameter.backup.schedules != _|_ {
						schedules: [for s in parameter.backup.schedules {
							name: s.name
							if s.schedule != _|_ {schedule: s.schedule}
							if s.frequency != _|_ {frequency: s.frequency}
							backupMethod: s.method
							strategies: [{
								if s.keyspace != _|_ {
									name:     s.keyspace
									scope:    "Keyspace"
									keyspace: s.keyspace
								}
								if s.keyspace == _|_ {
									name:  "all"
									scope: "Cluster"
								}
							}]
							resources: {requests: {cpu: "100m", memory: "256Mi"}, limits: memory: "1Gi"}
							successfulJobsHistoryLimit: 3
							failedJobsHistoryLimit:     3
							Placement
						}]
					}
				}
			}
			keyspaces: [for k in parameter.keyspaces {(Keyspace & {"k": k}).out}]
		}
	}

	outputs: {
		// The init script Vitess's tablets run on an empty data directory, as upstream ships it for each major. It
		// creates Vitess's internal users, socket-only but vt_repl, and sets no password: no credential is in it.
		"init-db": {
			apiVersion: "v1"
			kind:       "Secret"
			metadata: name: InitDB
			type: "Opaque"
			stringData: "init_db.sql": InitScript
		}
		// vtgate's Service names carry a hash; this one is stable, named for the component.
		service: {
			apiVersion: "v1"
			kind:       "Service"
			metadata: name: context.name
			spec: {
				selector: {"planetscale.com/cluster": context.name, "planetscale.com/component": "vtgate"}
				ports: [{name: "mysql", port: 3306, targetPort: 3306, protocol: "TCP"}]
			}
		}
		if parameter.tls != _|_ if parameter.tls.issuer != _|_ {
			certificate: {
				apiVersion: "cert-manager.io/v1"
				kind:       "Certificate"
				metadata: name: TLS
				spec: {
					secretName: TLS
					issuerRef: {name: parameter.tls.issuer.name, kind: parameter.tls.issuer.kind}
					dnsNames: [context.name, "\(context.name).\(context.namespace)", "\(context.name).\(context.namespace).svc", "\(context.name).\(context.namespace).svc.cluster.local"]
				}
			}
		}
		if parameter.backup != _|_ {
			// The account the operator's backup subcontroller runs as here, inventorying the cluster's backups.
			"backup-account": {
				apiVersion: "v1"
				kind:       "ServiceAccount"
				metadata: name: Backup
			}
			"backup-role": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "Role"
				metadata: name: Backup
				rules: [{
					apiGroups: ["planetscale.com"]
					resources: ["vitessshards", "vitessshards/status", "vitessshards/finalizers", "vitessbackups", "vitessbackups/status", "vitessbackups/finalizers", "vitessbackupstorages", "vitessbackupstorages/status", "vitessbackupstorages/finalizers"]
					verbs: ["*"]
				}, {
					// The events it records on the VitessBackupStorage.
					apiGroups: [""]
					resources: ["events"]
					verbs: ["create", "patch"]
				}]
			}
			"backup-binding": {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "RoleBinding"
				metadata: name: Backup
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: Backup}
				subjects: [{kind: "ServiceAccount", name: Backup, namespace: context.namespace}]
			}
		}
		if parameter.isolation.enabled {
			// vtctld, vttablet, mysqld, vtorc and etcd take no credentials: only the cluster's own pods, the crate's step
			// Jobs and the operator may reach them.
			"network-policy-internal": {
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: name: "\(context.name)-vitess-internal"
				spec: {
					podSelector: {
						matchLabels: "planetscale.com/cluster": context.name
						matchExpressions: [{key: "planetscale.com/component", operator: "NotIn", values: ["vtgate"]}]
					}
					policyTypes: ["Ingress"]
					ingress: [{from: [
						{podSelector: matchLabels: "planetscale.com/cluster": context.name},
						{podSelector: matchLabels: "vitess.oam.dev/step": context.name},
						{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.isolation.operatorNamespace},
					]}]
				}
			}
			// vtgate takes MySQL clients from the namespace, and from clients; its other ports, the cluster's own.
			"network-policy-vtgate": {
				apiVersion: "networking.k8s.io/v1"
				kind:       "NetworkPolicy"
				metadata: name: "\(context.name)-vitess-vtgate"
				spec: {
					podSelector: matchLabels: {"planetscale.com/cluster": context.name, "planetscale.com/component": "vtgate"}
					policyTypes: ["Ingress"]
					ingress: [{
						from: [
							{podSelector: matchLabels: "planetscale.com/cluster": context.name},
							{podSelector: matchLabels: "vitess.oam.dev/step": context.name},
							{namespaceSelector: matchLabels: "kubernetes.io/metadata.name": parameter.isolation.operatorNamespace},
						]
					}, {
						ports: [{port: 3306, protocol: "TCP"}]
						from: [
							{podSelector: {}},
							if parameter.isolation.clients != _|_ for c in parameter.isolation.clients {
								if c.namespaces != _|_ {namespaceSelector: matchLabels: c.namespaces}
								if c.pods != _|_ {podSelector: matchLabels: c.pods}
							},
						]
					}]
				}
			}
		}
		if parameter.monitoring {
			podmonitor: {
				apiVersion: "monitoring.coreos.com/v1"
				kind:       "PodMonitor"
				metadata: name: "\(context.name)-vitess"
				spec: {
					selector: matchLabels: "planetscale.com/cluster": context.name
					podMetricsEndpoints: [{port: "web"}, {port: "metrics"}]
				}
			}
		}
	}

	// Addon templates and definitions both refuse through errs here.
	let Names = [for k in parameter.keyspaces {k.name}]
	errs: [
		if parameter.users == _|_ && !parameter.allowPasswordless {"users names the Secret holding vtgate's users.json; leave it out only with allowPasswordless, for a test cluster"},
		if parameter.users != _|_ && parameter.allowPasswordless {"users and allowPasswordless are set together: vtgate takes the users Secret's passwords, so turn allowPasswordless off"},
		if parameter.tls != _|_ if parameter.tls.issuer != _|_ if parameter.tls.secret != _|_ {"tls takes an issuer or a secret, not both"},
		if parameter.requireTLS && TLS == "" {"requireTLS needs tls: an issuer to make vtgate's certificate, or the Secret holding it"},
		if parameter.vtadmin != _|_ if parameter.vtadmin.rbac == _|_ if !parameter.vtadmin.readOnly {"vtadmin with no rbac lets anyone who reaches it change the cluster: name its RBAC file's Secret, or set readOnly"},
		if parameter.externalLockserver != _|_ if parameter.externalLockserver.tls == _|_ if !parameter.externalLockserver.allowInsecure {"externalLockserver has no tls: name the Secret holding its client certificate, or set allowInsecure for a lockserver on a network you trust"},
		for k in parameter.keyspaces if k.durability == "semi_sync" && k.tablets.replicas < 2 {"keyspace \(k.name) is semi_sync with \(k.tablets.replicas) replica tablet: the primary needs a replica to acknowledge each write, so give it 2 or more, or durability none"},
		for k in parameter.keyspaces if k.reshardTo != _|_ if k.reshardTo == k.shards {"keyspace \(k.name) reshards to \(k.shards) shards, which it has: set reshardTo to another count, or leave it out"},
		for k in parameter.keyspaces if strings.HasPrefix(k.name, "vt_") || k.name == "_vt" {"keyspace \(k.name) takes a name Vitess keeps for itself"},
		for i, n in Names for j, m in Names if i < j && n == m {"keyspace \(n) is listed twice"},
		if parameter.backup != _|_ if parameter.backup.schedules != _|_ if parameter.version == "23" {"backup schedules need Vitess 24 and operator 2.17: until the cluster is on 24, take backups with the vitess/v1alpha1/backup step"},
		if parameter.backup != _|_ if parameter.backup.schedules != _|_ for s in parameter.backup.schedules if (s.schedule == _|_) == (s.frequency == _|_) {"backup schedule \(s.name) takes a schedule or a frequency, one of them"},
	]

	parameter: {
		// +usage=Vitess major the cluster runs: 24, or 23 for a cluster on its way up. Required, so an addon upgrade never moves a cluster's major: change it here, one major at a time, after the addon runs the operator for the next one
		// +ui:label=Vitess Version
		// +ui:optionLabel=24:Vitess 24 (v24.0.6)
		// +ui:optionLabel=23:Vitess 23 (v23.0.9)
		version: "24" | "23"
		// +usage=MySQL major the tablets run. 8.4 for a new cluster; 8.0 to 8.4 is one way, through prepareMySQL84 first. Default: 8.4
		// +ui:label=MySQL
		// +ui:optionLabel=8.4:MySQL 8.4
		// +ui:optionLabel=8.0:MySQL 8.0
		mysql: *"8.4" | "8.0"
		// +usage=Prepare a MySQL 8.0 cluster for 8.4: each tablet restarts with innodb_fast_shutdown=0, so it shuts down clean. Apply this on its own and wait for every tablet to restart; then set mysql to 8.4 and turn this off. The addon's policy refuses 8.4 before this has been applied
		// +ui:advanced
		// +ui:label=Prepare for MySQL 8.4
		prepareMySQL84: *false | bool
		// +usage=Cells, Vitess's failure domains: each runs a vtgate and a tablet of every keyspace in each pool. Default: one cell, zone1
		// +ui:label=Cells
		// +ui:rowKey=name
		// +ui:itemLabel=name
		cells: *[{name: "zone1"}] | [...{
			// +usage=Cell name, lower case, which never changes
			// +ui:label=Name
			// +ui:placeholder=zone1
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=The zone its pods run in, as the nodes' topology.kubernetes.io/zone label says. Default: anywhere
			// +ui:label=Zone
			zone?: string
		}] & [_, ...]
		// +usage=The Secret, in the Application's namespace, holding vtgate's users as a users.json file, each user with a Password or a MysqlNativePassword hash: see the addon docs. vtgate reads it again every 30 seconds. Required unless allowPasswordless
		// +ui:label=Users Secret
		users?: {
			// +usage=The Secret's name
			// +ui:label=Secret
			// +ui:placeholder=orders-vtgate-users
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=The key holding users.json. Default: users.json
			// +ui:label=Key
			key: *"users.json" | string
		}
		// +usage=Let anyone who reaches vtgate in, with any user and no password, for a test cluster. The component's status warns while it is on
		// +ui:advanced
		// +ui:label=Allow No Password
		allowPasswordless: *false | bool
		// +usage=vtgate's replicas in each cell, and their CPU and memory
		// +ui:label=Gateway
		gateway: {
			// +usage=vtgate replicas in each cell. Default: 1
			// +ui:label=Replicas
			replicas: *1 | int & >=1
			// +usage=CPU and memory for each vtgate. Default: 100m and 256Mi requested, 256Mi at most
			// +ui:label=Resources
			resources?: {
				// +usage=What it is guaranteed
				// +ui:label=Requests
				requests?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:placeholder=100m
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=256Mi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
				// +usage=The most it may use
				// +ui:label=Limits
				limits?: {
					// +usage=CPU, in cores (0.5) or millicores (500m)
					// +ui:placeholder=500m
					// +ui:label=CPU
					// +ui:type=CPU
					cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
					// +usage=Memory, in bytes or with a suffix such as Mi or Gi
					// +ui:placeholder=512Mi
					// +ui:type=Memory
					memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				}
			}
		}
		// +usage=TLS for MySQL clients on vtgate: a cert-manager issuer to make its certificate, or a Secret holding it (tls.crt and tls.key)
		// +ui:label=TLS
		// +ui:oneOf
		tls?: close({
			// +usage=The cert-manager issuer that signs vtgate's certificate, for the component's name and its Service's DNS names
			// +ui:label=Issuer
			// +ui:requiresAddon=cert-manager
			issuer: {
				// +usage=The issuer's name
				// +ui:label=Name
				// +ui:placeholder=platform-ca
				name: string
				// +usage=ClusterIssuer or Issuer, which must be in the Application's namespace. Default: ClusterIssuer
				// +ui:label=Kind
				kind: *"ClusterIssuer" | "Issuer"
			}
		}) | close({
			// +usage=A kubernetes.io/tls Secret in the Application's namespace holding vtgate's certificate and key
			// +ui:label=Secret
			secret: {
				// +usage=The Secret's name
				// +ui:label=Name
				name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			}
		})
		// +usage=Refuse MySQL clients that don't use TLS. Needs tls
		// +ui:label=Require TLS
		requireTLS: *false | bool
		// +usage=Keyspaces, each a database with its own shards. A keyspace's name never changes. Take one out by scaling its tablets to 0 first, as the operator keeps it until then
		// +ui:label=Keyspaces
		// +ui:rowKey=name
		// +ui:itemLabel=name
		keyspaces: *[] | [...{
			// +usage=Keyspace name, which never changes
			// +ui:label=Name
			// +ui:placeholder=commerce
			name: =~"^[a-z0-9]([_a-z0-9]*[a-z0-9])?$"
			// +usage=Shards, split evenly by key range: 1 for an unsharded keyspace. Change it only through reshardTo, as the addon's policy refuses a change in place, which would drop the data. Default: 1
			// +ui:label=Shards
			shards: *1 | int & >=1 & <=256
			// +usage=Shards to reshard to: the operator brings them up beside the current ones; the vreplication step copies the data and switches traffic over; then set shards to this and take reshardTo out
			// +ui:label=Reshard To
			reshardTo?: int & >=1 & <=256
			// +usage=Tablets in each shard, in each cell
			// +ui:label=Tablets
			tablets: {
				// +usage=Replica tablets, one of which is the primary. Default: 2
				// +ui:label=Replicas
				replicas: *2 | int & >=1
				// +usage=Read-only tablets, for analytics and backups, never primary. Default: 0
				// +ui:label=Read Only
				rdonly: *0 | int & >=0
			}
			// +usage=semi_sync has the primary wait for a replica to take each write, so a failover loses nothing; none doesn't wait. Default: semi_sync
			// +ui:label=Durability
			// +ui:optionLabel=semi_sync:Semi-sync
			// +ui:optionLabel=none:None
			durability: *"semi_sync" | "none"
			// +usage=Each tablet's data volume
			// +ui:label=Storage
			storage: {
				// +usage=Size of each tablet's volume, such as 10Gi. Default: 10Gi
				// +ui:label=Size
				// +ui:type=Memory
				size: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				// +usage=StorageClass of the volumes. Default: the cluster's default
				// +ui:label=Storage Class
				class?: string
			}
			// +usage=CPU and memory for each tablet's vttablet and mysqld. Default: vttablet 100m and 256Mi; mysqld 100m and 512Mi, 1Gi at most
			// +ui:advanced
			// +ui:label=Resources
			resources?: {
				// +usage=vttablet's
				// +ui:label=vttablet
				vttablet?: {
					// +usage=What it is guaranteed
					// +ui:label=Requests
					requests?: {
						// +usage=CPU, in cores (0.5) or millicores (500m)
						// +ui:placeholder=100m
						// +ui:label=CPU
						// +ui:type=CPU
						cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
						// +usage=Memory, in bytes or with a suffix such as Mi or Gi
						// +ui:placeholder=256Mi
						// +ui:type=Memory
						memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
					}
					// +usage=The most it may use
					// +ui:label=Limits
					limits?: {
						// +usage=CPU, in cores (0.5) or millicores (500m)
						// +ui:placeholder=500m
						// +ui:label=CPU
						// +ui:type=CPU
						cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
						// +usage=Memory, in bytes or with a suffix such as Mi or Gi
						// +ui:placeholder=512Mi
						// +ui:type=Memory
						memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
					}
				}
				// +usage=mysqld's
				// +ui:label=mysqld
				mysqld?: {
					// +usage=What it is guaranteed
					// +ui:label=Requests
					requests?: {
						// +usage=CPU, in cores (0.5) or millicores (500m)
						// +ui:placeholder=100m
						// +ui:label=CPU
						// +ui:type=CPU
						cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
						// +usage=Memory, in bytes or with a suffix such as Mi or Gi
						// +ui:placeholder=256Mi
						// +ui:type=Memory
						memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
					}
					// +usage=The most it may use
					// +ui:label=Limits
					limits?: {
						// +usage=CPU, in cores (0.5) or millicores (500m)
						// +ui:placeholder=500m
						// +ui:label=CPU
						// +ui:type=CPU
						cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
						// +usage=Memory, in bytes or with a suffix such as Mi or Gi
						// +ui:placeholder=512Mi
						// +ui:type=Memory
						memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
					}
				}
			}
			// +usage=The MySQL database the keyspace's shards hold. Default: vt_ and the keyspace's name
			// +ui:advanced
			// +ui:label=Database Name
			databaseName?: string
		}]
		// +usage=Backups to S3 or a volume, made by the backup step or on a schedule. New tablets restore from the latest backup, so a cluster that scales needs one. The backups stay when the cluster goes
		// +ui:label=Backups
		backup?: {
			// +usage=Where backups go
			// +ui:label=Location
			// +ui:oneOf
			location: close({
				// +usage=An S3 bucket, on AWS or any S3-compatible store such as SeaweedFS or Ceph's
				// +ui:label=S3
				s3: {
					// +usage=The bucket's name
					// +ui:label=Bucket
					// +ui:placeholder=vitess-backups
					bucket: string
					// +usage=The store's URL, with its scheme, for a store other than AWS, such as http://seaweedfs-s3.storage.svc:8333. Default: AWS's endpoint for region
					// +ui:label=Endpoint
					// +ui:placeholder=http://seaweedfs-s3.storage.svc:8333
					endpoint?: =~"^https?://[^/\\s]+$"
					// +usage=The bucket's region. Default: us-east-1
					// +ui:label=Region
					region: *"us-east-1" | string
					// +usage=Address the bucket as a path, as most stores other than AWS need
					// +ui:label=Path Style
					pathStyle: *false | bool
					// +usage=A prefix for the backups' keys, for a bucket that holds other things too
					// +ui:label=Prefix
					prefix?: string
					// +usage=The Secret, in the Application's namespace, holding an AWS credentials file ([default], aws_access_key_id, aws_secret_access_key)
					// +ui:label=Credentials
					credentials: {
						// +usage=The Secret's name
						// +ui:label=Secret
						secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
						// +usage=The key holding the file. Default: credentials
						// +ui:label=Key
						key: *"credentials" | string
					}
				}
			}) | close({
				// +usage=A PersistentVolumeClaim every tablet mounts, so one that is ReadWriteMany, in the Application's namespace
				// +ui:label=Volume
				volume: {
					// +usage=The claim's name
					// +ui:label=Claim
					claim: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				}
			})
			// +usage=builtin copies the files with mysqld stopped on a replica; xtrabackup copies them with it running. Never changes once backups exist. Default: builtin
			// +ui:label=Engine
			// +ui:optionLabel=builtin:Built in
			// +ui:optionLabel=xtrabackup:XtraBackup
			engine: *"builtin" | "xtrabackup"
			// +usage=Backups on a schedule, each of one keyspace or of every keyspace. Vitess 24 only
			// +ui:label=Schedules
			// +ui:rowKey=name
			// +ui:itemLabel=name
			schedules?: [...{
				// +usage=The schedule's name, unique in the cluster
				// +ui:label=Name
				// +ui:placeholder=nightly
				name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				// +usage=When to back up, in cron format, such as 0 2 * * * for 02:00 every day. Set this or frequency
				// +ui:label=Schedule
				// +ui:type=Cron
				schedule?: string
				// +usage=How often to back up, such as 6h, which the operator staggers across the shards. Set this or schedule
				// +ui:label=Frequency
				// +ui:type=Duration
				frequency?: =~"^[0-9]+(m|h)$"
				// +usage=The keyspace to back up. Default: every keyspace
				// +ui:label=Keyspace
				keyspace?: string
				// +usage=vtctldclient has a serving replica take the backup; vtbackup starts a pod of its own that restores the latest backup, catches up and backs up again, with a volume of its own. Default: vtctldclient
				// +ui:label=Method
				// +ui:optionLabel=vtctldclient:A serving replica
				// +ui:optionLabel=vtbackup:A vtbackup pod
				method: *"vtctldclient" | "vtbackup"
			}]
		}
		// +usage=A lockserver you run, for the cluster's global topology, in place of the three etcd pods the operator deploys for each cluster. Several clusters may share one, each under a root path of its own
		// +ui:advanced
		// +ui:label=External Lockserver
		externalLockserver?: {
			// +usage=The lockserver's client address, as host:port
			// +ui:label=Address
			// +ui:placeholder=etcd.platform.svc:2379
			address: =~"^[^/\\s:]+:[0-9]+$"
			// +usage=The path this cluster's data lives under, unique to the cluster
			// +ui:label=Root Path
			// +ui:placeholder=/vitess/orders
			rootPath: =~"^/"
			// +usage=Vitess's topology plugin for it. Default: etcd2
			// +ui:label=Implementation
			implementation: *"etcd2" | "consul" | "zk2"
			// +usage=The Secret, in the Application's namespace, holding the client certificate for an etcd lockserver: ca.crt, tls.crt and tls.key
			// +ui:label=TLS
			tls?: {
				// +usage=The Secret's name
				// +ui:label=Secret
				secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			}
			// +usage=Connect with no client certificate, to a lockserver on a network you trust
			// +ui:label=Allow Insecure
			allowInsecure: *false | bool
		}
		// +usage=VTAdmin, Vitess's web console: its RBAC file's Secret, or read-only. Default: off
		// +ui:advanced
		// +ui:label=VTAdmin
		vtadmin?: {
			// +usage=The Secret, in the Application's namespace, holding VTAdmin's RBAC file, which says who may do what
			// +ui:label=RBAC
			rbac?: {
				// +usage=The Secret's name
				// +ui:label=Secret
				secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=The key holding the file. Default: rbac.yaml
				// +ui:label=Key
				key: *"rbac.yaml" | string
			}
			// +usage=Show the cluster and change nothing
			// +ui:label=Read Only
			readOnly: *false | bool
			// +usage=The address browsers reach VTAdmin's API at. Default: http://localhost:14001, for a port-forward
			// +ui:label=API Address
			apiAddress: *"http://localhost:14001" | =~"^https?://"
		}
		// +usage=NetworkPolicies keeping vtctld, the tablets, mysqld, vtorc and etcd, which take no credentials, to the cluster's own pods, the crate's steps and the operator, and vtgate's MySQL port to the namespace and clients. Needs a CNI that enforces NetworkPolicies
		// +ui:label=Isolation
		isolation: {
			// +usage=Render the NetworkPolicies. Default: on
			// +ui:label=Enabled
			enabled: *true | bool
			// +usage=More clients that may reach vtgate's MySQL port, by namespace labels, pod labels, or both
			// +ui:label=Clients
			clients?: [...{
				// +usage=Labels of the namespaces they run in, such as kubernetes.io/metadata.name: shop
				// +ui:label=Namespaces
				namespaces?: [string]: string
				// +usage=Labels of the pods
				// +ui:label=Pods
				pods?: [string]: string
			}]
			// +usage=The namespace the operator runs in. Default: vitess-system
			// +ui:advanced
			// +ui:label=Operator Namespace
			operatorNamespace: *"vitess-system" | string
		}
		// +usage=Refuse deleting the cluster, which deletes every tablet volume and its data. To delete it, turn this off and apply that on its own first. Default: on
		// +ui:label=Deletion Protection
		deletionProtection: *true | bool
		// +usage=How changes roll out: Immediate restarts one tablet per shard at a time, with planned reparents; External waits until something sets the rollout.planetscale.com/released annotation. Default: Immediate
		// +ui:advanced
		// +ui:label=Update Strategy
		updateStrategy: *"Immediate" | "External"
		// +usage=mysqld-exporter beside each mysqld, and a PodMonitor for every Vitess pod, for the prometheus addon's Prometheus
		// +ui:advanced
		// +ui:label=Monitoring
		// +ui:requiresAddon=prometheus
		monitoring: *false | bool
		// +usage=Registry to pull Vitess's images from in place of Docker Hub and quay.io, such as a mirror's registry.example.com, holding vitess/lite, vitess/vtadmin, prom/mysqld-exporter and coreos/etcd
		// +ui:advanced
		// +ui:label=Image Registry
		// +ui:placeholder=registry.example.com
		imageRegistry?: =~"^[^/\\s]+(/[^/\\s]+)*/?$"
		// +usage=Names of Secrets in the Application's namespace to pull the images with
		// +ui:advanced
		// +ui:label=Image Pull Secrets
		imagePullSecrets?: [...string]
		// +usage=Taints every Vitess pod tolerates. Vitess publishes amd64 images only: on a cluster with arm64 nodes, place the pods on amd64 ones with affinity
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
		// +usage=Kubernetes affinity rules for every Vitess pod, as in a pod spec, such as a node affinity on kubernetes.io/arch In amd64
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Affinity
		affinity?: {
			// +usage=Nodes the pods may run on
			// +ui:label=Node Affinity
			nodeAffinity?: {
				// +usage=Node rules that must hold; a node matching any one term will do
				// +ui:label=Required
				requiredDuringSchedulingIgnoredDuringExecution?: {
					// +usage=Terms, any one of which a node must match
					// +ui:label=Node Selector Terms
					nodeSelectorTerms: [...{
						// +usage=Node labels that must match
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
						// +usage=Node fields that must match, such as metadata.name
						// +ui:label=Match Fields
						matchFields?: [...{
							// +usage=Node field to match, such as metadata.name
							key: string
							// +usage=How the field is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
					}]
				}
				// +usage=Node rules the scheduler tries to meet, each with a weight
				// +ui:label=Preferred
				preferredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Weight, from 1 to 100
					weight: int & >=1 & <=100
					// +usage=The node rule
					preference: {
						// +usage=Node labels that must match
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
						// +usage=Node fields that must match, such as metadata.name
						// +ui:label=Match Fields
						matchFields?: [...{
							// +usage=Node field to match, such as metadata.name
							key: string
							// +usage=How the field is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
							// +usage=Values for In and NotIn, or one number for Gt and Lt
							values?: [...string]
						}]
					}
				}]
			}
			// +usage=Pods to run alongside
			// +ui:label=Pod Affinity
			podAffinity?: {
				// +usage=Rules that must hold to schedule a pod
				// +ui:label=Required
				requiredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}]
				// +usage=Rules the scheduler tries to meet, each with a weight
				// +ui:label=Preferred
				preferredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Weight, from 1 to 100
					weight: int & >=1 & <=100
					// +usage=The rule
					// +ui:label=Rule
					podAffinityTerm: {
						// +usage=Pods to place relative to
						// +ui:label=Label Selector
						labelSelector?: {
							// +usage=Labels the pods must have
							// +ui:label=Match Labels
							matchLabels?: [string]: string
							// +usage=Label rules the pods must meet
							// +ui:label=Match Expressions
							matchExpressions?: [...{
								// +usage=Label to match
								key: string
								// +usage=How the label is matched
								operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
								// +usage=Values for In and NotIn
								values?: [...string]
							}]
						}
						// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
						// +ui:label=Topology Key
						topologyKey: string
						// +usage=Namespaces of those pods; leave empty for this pod's own
						namespaces?: [...string]
					}
				}]
			}
			// +usage=Pods to keep away from, such as other replicas
			// +ui:label=Pod Anti-Affinity
			podAntiAffinity?: {
				// +usage=Rules that must hold to schedule a pod
				// +ui:label=Required
				requiredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Pods to place relative to
					// +ui:label=Label Selector
					labelSelector?: {
						// +usage=Labels the pods must have
						// +ui:label=Match Labels
						matchLabels?: [string]: string
						// +usage=Label rules the pods must meet
						// +ui:label=Match Expressions
						matchExpressions?: [...{
							// +usage=Label to match
							key: string
							// +usage=How the label is matched
							operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
							// +usage=Values for In and NotIn
							values?: [...string]
						}]
					}
					// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
					// +ui:label=Topology Key
					topologyKey: string
					// +usage=Namespaces of those pods; leave empty for this pod's own
					namespaces?: [...string]
				}]
				// +usage=Rules the scheduler tries to meet, each with a weight
				// +ui:label=Preferred
				preferredDuringSchedulingIgnoredDuringExecution?: [...{
					// +usage=Weight, from 1 to 100
					weight: int & >=1 & <=100
					// +usage=The rule
					// +ui:label=Rule
					podAffinityTerm: {
						// +usage=Pods to place relative to
						// +ui:label=Label Selector
						labelSelector?: {
							// +usage=Labels the pods must have
							// +ui:label=Match Labels
							matchLabels?: [string]: string
							// +usage=Label rules the pods must meet
							// +ui:label=Match Expressions
							matchExpressions?: [...{
								// +usage=Label to match
								key: string
								// +usage=How the label is matched
								operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
								// +usage=Values for In and NotIn
								values?: [...string]
							}]
						}
						// +usage=Node label that defines the domain, such as kubernetes.io/hostname or topology.kubernetes.io/zone
						// +ui:label=Topology Key
						topologyKey: string
						// +usage=Namespaces of those pods; leave empty for this pod's own
						namespaces?: [...string]
					}
				}]
			}
		}
	}
}
