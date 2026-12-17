import "vela/test"

_substrate: addon: ".."

_kagent: "spiffe://cluster.local/ns/kagent/sa/kagent-controller"
_cli:    "system:serviceaccount:ate-system:ate-client"
_oci:    "oci://ghcr.io/kagent-dev/substrate/helm"
_bootstrap: {type: "task", dependsOn: ["agent-substrate-bootstrap-access"]}

// Defaults and installers

"installs the four charts in order, from the fork's OCI registry at the pinned version, into ate-system": test.#AddonRender & _substrate & {
	expect: components: {
		"substrate-crds": {
			type: "helmchart"
			properties: {
				chart: {source: "\(_oci)/substrate-crds", version: "1.0.1", repoURL?: _|_}
				release: {name: "substrate-crds", namespace: "ate-system"}
				values: {}
			}
		}
		"substrate-podcert": {
			dependsOn: ["substrate-crds"]
			properties: {
				chart: {source: "\(_oci)/substrate-podcert", version: "1.0.1"}
				release: {name: "substrate-podcert", namespace: "ate-system"}
				// No client gets database login certificates by default.
				values: {}
				healthStatus: [{resource: {kind: "Deployment", name: "podcertificate-controller"}, condition: type: "Available"}]
			}
		}
		"substrate-atelet": {
			dependsOn: ["substrate-podcert"]
			properties: {
				chart: {source: "\(_oci)/substrate-atelet", version: "1.0.1"}
				release: {name: "substrate-atelet", namespace: "ate-system"}
				healthStatus?: _|_
			}
		}
		substrate: {
			dependsOn: ["substrate-atelet"]
			properties: {
				chart: {source: "\(_oci)/substrate", version: "1.0.1"}
				release: {name: "substrate", namespace: "ate-system"}
				healthStatus: [{resource: {kind: "Deployment", name: "ate-api-server"}, condition: type: "Available"}]
			}
		}
	}
}

"every chart waits for the bootstrap Job, through the CRDs chart": test.#AddonRender & _substrate & {
	expect: application: spec: {
		components: [{
			name: =~"^substrate-crds$"
			dependsOn: [=~"^agent-substrate-bootstrap-[0-9a-f]{10}$"]
		}] @contains()
	}
}

"sets atelet to the bundled RustFS, reading its keys from the Secret the bootstrap Job makes": test.#AddonRender & _substrate & {
	expect: components: "substrate-atelet": properties: values: {
		preview: ["PerTemplateSnapshotLocation", "GoldenEgressPolicy"]
		objectStore: {
			backend:           "s3"
			endpoint:          "http://rustfs.ate-system.svc:9000"
			region:            "us-east-1"
			pathStyle:         true
			credentialsSecret: "rustfs-credentials"
		}
		atelet?:            _|_
		otel?:              _|_
		global?:            _|_
		objectStorePlugin?: _|_
	}
}

"sets the substrate chart: no atelet of its own, the database Secrets, kagent's controller and kubectl ate as owners": test.#AddonRender & _substrate & {
	expect: components: substrate: properties: values: {
		preview: ["PerTemplateSnapshotLocation", "GoldenEgressPolicy"]
		atelet: enabled: false
		postgres: {
			// From the CloudNativePG cluster's role Secrets.
			readWriteConnectionStringSecretRef: {name: "substrate-postgres-readwrite", key: "uri"}
			ownerConnectionStringSecretRef: {name: "substrate-postgres-owner", key: "uri"}
			readWriteRole:       "substrate_readwrite"
			ownerRole:           "substrate_owner"
			schema:              "substrate"
			clientCertificates?: _|_
		}
		rustfs: {storageSize: "10Gi", enabled?: _|_, accessKey?: _|_, secretKey?: _|_}
		ateApi: {
			logLevel: "info"
			authorization: bootstrapOwners: [_kagent, _cli]
			snapshotLocation?: _|_
		}
		atenetRouter: ingressAllowedSPIFFEIDs: [_kagent]
		credentialProvider: namespacePolicies: [{atespace: "kagent", allowedNamespaces: ["kagent"]}]
		otel?:   _|_
		global?: _|_
	}
}

"runs the preflight ahead of the deploy, after the shared owners check, and the crate after both": test.#AddonRender & _substrate & {
	expect: application: spec: workflow: {
		steps: [{
			name: "install-owners"
			type: "agent-substrate-install-check"
		}, {
			name: "preflight"
			type: "agent-substrate-preflight"
			properties: {clusters: ["local"], image: =~"^alpine/k8s:1\\.35\\.10@sha256:"}
		}, {
			name: "namespace"
			type: "deploy"
			properties: policies: ["agent-substrate-namespace", "deploy-agent-substrate"]
		}, {
			name: "database"
			type: "deploy"
			properties: policies: ["agent-substrate-database", "deploy-agent-substrate-database"]
		}, {
			name: "deploy"
			type: "deploy"
			properties: policies: ["agent-substrate-components", "deploy-agent-substrate"]
		}, {
			// KubeVela's, for the crate, once the deploy has the CRDs up.
			name: "crate-agent-substrate"
		}] @exact()
	}
	expect: {
		definitions: {WorkflowStepDefinition: {"agent-substrate-install-check": _, "agent-substrate-preflight": _}} @exact()
	}
}

"deploys to the hub alone unless clusters are named, and the preflight checks the same clusters": test.#AddonRender & _substrate & {
	parameter: clusters: ["local", "edge-1"]
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-agent-substrate", properties: clusters: ["local", "edge-1"]}] @contains()
		workflow: {
			steps: [{name: "preflight", properties: clusters: ["local", "edge-1"]}] @contains()
		}
	}
}

"keeps the CRDs, ate-system with the CA pools in it, gvisor-default and the database when the addon is disabled": test.#AddonRender & _substrate & {
	expect: application: spec: {
		policies: [{
			name: "agent-substrate-keep-crds"
			type: "garbage-collect"
			properties: rules: [{
				selector: {componentNames: ["substrate-crds", "substrate-podcert", "substrate-atelet", "substrate"], resourceTypes: ["CustomResourceDefinition"]}
				strategy: "never"
			}]
		}, {
			name: "agent-substrate-bootstrap-clean-up"
			type: "garbage-collect"
			properties: rules: [
				{selector: resourceTypes: ["Job"], propagation: "cascading"},
				{selector: {componentNames: ["agent-substrate-bootstrap-namespace"], resourceTypes: ["Namespace"]}, strategy: "never"},
				{selector: {componentNames: ["substrate"], resourceTypes: ["SandboxConfig"]}, strategy: "never"},
				{selector: {componentNames: ["substrate-postgres"], resourceTypes: ["Cluster"]}, strategy: "never"},
			]
		}, {
			name: "agent-substrate-bootstrap-adopt-kept"
			type: "take-over"
			properties: rules: [
				{selector: {componentNames: ["agent-substrate-bootstrap-namespace"], resourceTypes: ["Namespace"]}},
				{selector: {componentNames: ["substrate"], resourceTypes: ["SandboxConfig"]}},
				{selector: {componentNames: ["substrate-postgres"], resourceTypes: ["Cluster"]}},
			]
		}] @contains()
	}
}

"keepCRDs false drops the CRD keep rule": test.#AddonRender & _substrate & {
	parameter: keepCRDs: false
	expect: application: spec: {
		policies: [{name: "agent-substrate-keep-crds"}] @contains() @not()
	}
}

"keepCRDs false still keeps ate-system": test.#AddonRender & _substrate & {
	parameter: keepCRDs: false
	expect: application: spec: {
		policies: [{name: "agent-substrate-bootstrap-clean-up"}] @contains()
	}
}

"chartInstall false installs no chart": test.#AddonRender & _substrate & {
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{type: "helmchart"}] @contains() @not()
	}
	expect: components: "crate-agent-substrate": _
}

"chartInstall false runs no bootstrap Job": test.#AddonRender & _substrate & {
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{type: "task"}] @contains() @not()
	}
}

"chartInstall false gives no bootstrap access": test.#AddonRender & _substrate & {
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{name: "agent-substrate-bootstrap-access"}] @contains() @not()
	}
}

"chartInstall false runs no preflight": test.#AddonRender & _substrate & {
	parameter: chartInstall: false
	expect: application: spec: workflow: {
		steps: [{type: "agent-substrate-preflight"}] @contains() @not()
	}
}

// The bootstrap Job

"the bootstrap Job runs kubectl ate 1.0.1, checked against pinned checksums, and carries no key": test.#AddonRender & _substrate & {
	expect: application: spec: {
		components: [_bootstrap & {
			name: =~"^agent-substrate-bootstrap-[0-9a-f]{10}$"
			properties: {
				image:   =~"^alpine/k8s:1\\.35\\.10@sha256:[0-9a-f]{64}$"
				restart: "OnFailure"
				cmd: ["sh", "-c", =~"kubectl-ate admin make-ca-pool|\\$ate\" admin make-ca-pool"]
				env: [
					{name: "HOME", value: "/tmp"},
					{name: "NAMESPACE", value: "ate-system"},
					{name: "ATE_VERSION", value: "v1.0.1"},
					{name: "ATE_URL", value: "https://github.com/kagent-dev/substrate/releases/download/v1.0.1"},
					{name: "ATE_SHA256_AMD64", value: "455a3c465e9473575083cb54d5646eac0ba6f299f8e1b7e42077a3997c17afaa"},
					{name: "ATE_SHA256_ARM64", value: "e3973b4fffd1a509beec322cae4bdfc63b9dc9057bcd9ce858565bb9436d5b32"},
					{name: "OWNER_SECRET", value: "substrate-postgres-owner"},
					{name: "OWNER_KEY", value: "uri"},
					{name: "READWRITE_SECRET", value: "substrate-postgres-readwrite"},
					{name: "READWRITE_KEY", value: "uri"},
					{name: "CHART_VERSION", value: "1.0.1"},
					{name: "RUSTFS_CHART", value: "\(_oci)/substrate"},
				]
			}
		}] @contains()
	}
}

"the bootstrap Job makes each pool only when missing, and waits for the database Secrets": test.#AddonRender & _substrate & {
	expect: application: spec: {
		components: [_bootstrap & {
			properties: cmd: [_, _, =~"(?s)pool service-dns-ca-pool ED25519\\s+pool pod-identity-ca-pool ED25519\\s+pool postgres-ca-pool ED25519\\s+pool actor-id-ca-pool ECDSAP256\\s+pool egress-mitm-ca-pool ECDSAP256"]
			properties: cmd: [_, _, =~"has secret \"\\$1\" && return 0"]
			properties: cmd: [_, _, =~"admin make-jwt-pool --secret-namespace \"\\$NAMESPACE\" --name actor-id-jwt-pool"]
			properties: cmd: [_, _, =~"create configmap ate-api-authentication"]
			properties: cmd: [_, _, =~"\"\\$OWNER_SECRET=\\$OWNER_KEY\" \"\\$READWRITE_SECRET=\\$READWRITE_KEY\""]
			// The RustFS keys come from the chart, at run time.
			properties: cmd: [_, _, =~"helm show values \"\\$RUSTFS_CHART\" --version \"\\$CHART_VERSION\""]
			properties: cmd: [_, _, !~"rustfsadmin"]
		}] @contains()
	}
}

"the bootstrap Job's access: ate-system first, then get on only the Secrets it makes or checks": test.#AddonRender & _substrate & {
	expect: components: "agent-substrate-bootstrap-namespace": properties: {
		objects: [{kind: "Namespace", metadata: name: "ate-system"}] @exact()
	}
	expect: components: "agent-substrate-bootstrap-access": dependsOn: ["agent-substrate-bootstrap-namespace"]
	expect: components: "agent-substrate-bootstrap-access": properties: {
		objects: [{
			kind: "ServiceAccount"
			metadata: {name: "agent-substrate-bootstrap", namespace: "vela-system"}
		}, {
			kind: "Role"
			metadata: {name: "agent-substrate-bootstrap", namespace: "ate-system"}
			rules: [
				{apiGroups: [""], resources: ["secrets", "configmaps"], verbs: ["create"]},
				{apiGroups: [""], resources: ["secrets"], verbs: ["get"], resourceNames: [
					"service-dns-ca-pool", "pod-identity-ca-pool", "postgres-ca-pool",
					"actor-id-ca-pool", "egress-mitm-ca-pool", "actor-id-jwt-pool", "actor-id-ca-certs",
					"substrate-postgres-owner", "substrate-postgres-readwrite", "rustfs-credentials",
				]},
				{apiGroups: [""], resources: ["configmaps"], verbs: ["get"], resourceNames: ["ate-api-authentication"]},
			]
		}, {
			kind: "RoleBinding"
		}, {
			kind: "ClusterRole"
			rules: [{nonResourceURLs: ["/.well-known/openid-configuration"], verbs: ["get"]}]
		}, {
			kind: "ClusterRoleBinding"
		}] @exact()
	}
}

"renders no Secret, and no key, anywhere": test.#AddonRender & _substrate & {
	parameter: objectStore: "s3"
	parameter: s3: {bucket: "agent-snapshots", region: "eu-west-1", credentialsSecret: "snapshots-aws"}
	expect: application: spec: {
		components: [{properties: {
			objects: [{kind: "Secret"}] @contains()
		}}] @contains() @not()
	}
	expect: components: substrate: properties: values: rustfs: {accessKey?: _|_, secretKey?: _|_}
}

"a mirror for kubectl ate and the Job's image": test.#AddonRender & _substrate & {
	parameter: bootstrap: {image: "registry.example.com/alpine/k8s:1.35.10", kubectlAteURL: "https://mirror.example.com/substrate/v1.0.1/"}
	expect: application: spec: {
		components: [_bootstrap & {
			properties: image: "registry.example.com/alpine/k8s:1.35.10"
			properties: {
				env: [{name: "ATE_URL", value: "https://mirror.example.com/substrate/v1.0.1"}] @contains()
			}
		}] @contains()
	}
}

"another database Secret is another bootstrap Job, waiting for that Secret": test.#AddonRender & _substrate & {
	parameter: database: {provider: "external", ownerSecret: "pg-owner"}
	expect: application: spec: {
		components: [_bootstrap & {
			properties: {
				env: [{name: "OWNER_SECRET", value: "pg-owner"}, {name: "OWNER_KEY", value: "ownerConnectionString"}] @contains()
			}
		}] @contains()
	}
	expect: components: "agent-substrate-bootstrap-access": properties: {
		objects: [{
			kind: "Role"
			rules: [_, {resourceNames: ["pg-owner"] @contains()}, _]
		}] @contains()
	}
}

// Installers and versions

"with Flux: four HelmReleases from the OCI repository, a component each, in order, after the bootstrap Job": test.#AddonRender & _substrate & {
	parameter: installWith: "flux"
	expect: components: {
		"substrate-crds": {
			dependsOn: [=~"^agent-substrate-bootstrap-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: {url: _oci, type: "oci"}
			}, {
				kind: "HelmRelease"
				metadata: name: "substrate-crds"
				spec: {releaseName: "substrate-crds", targetNamespace: "ate-system", dependsOn?: _|_}
			}] @exact()
		}
		"substrate-podcert": {
			dependsOn: ["substrate-crds"] @exact()
			properties: objects: [{
				kind: "HelmRelease"
				metadata: name: "substrate-podcert"
				spec: dependsOn: [{name: "substrate-crds", namespace: "vela-system"}]
			}] @exact()
		}
		"substrate-atelet": {
			dependsOn: ["substrate-podcert"] @exact()
			properties: objects: [{
				kind: "HelmRelease"
				metadata: name: "substrate-atelet"
				spec: dependsOn: [{name: "substrate-podcert", namespace: "vela-system"}]
			}] @exact()
		}
		substrate: {
			dependsOn: ["substrate-atelet"] @exact()
			properties: objects: [{
				kind: "HelmRelease"
				metadata: name: "substrate"
				spec: {
					dependsOn: [{name: "substrate-atelet", namespace: "vela-system"}]
					values: atelet: enabled: false
				}
			}] @exact()
		}
	}
	expect: application: spec: policies: [{name: "agent-substrate-gc-order", type: "garbage-collect", properties: order: "dependency"}] @contains()
	expect: plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}, {name: "cloudnative-pg", version: ">=1.0.0"}]
}

"with Argo CD: four Applications, each chart from its OCI path, a component each": test.#AddonRender & _substrate & {
	parameter: installWith: "argo"
	expect: components: {
		"substrate-crds": properties: objects: [{
			metadata: name: "substrate-crds"
			spec: source: {repoURL: "\(_oci)/substrate-crds", path: ".", targetRevision: "1.0.1"}
		}] @exact()
		"substrate-podcert": properties: objects: [{metadata: name: "substrate-podcert"}] @exact()
		"substrate-atelet": properties: objects: [{metadata: name: "substrate-atelet"}] @exact()
		substrate: properties: objects: [{
			metadata: name: "substrate"
			spec: destination: namespace: "ate-system"
		}] @exact()
	}
}

"takes another exact version": test.#AddonRender & _substrate & {
	parameter: version: "1.0.0"
	expect: components: {
		"substrate-crds": properties: chart: version: "1.0.0"
		substrate: properties: chart: version:        "1.0.0"
	}
}

"takes a range within 1.x with Flux": test.#AddonRender & _substrate & {
	parameter: {version: "~1.0.1", installWith: "flux"}
	expect: components: substrate: properties: {
		objects: [{kind: "HelmRelease", spec: chart: spec: version: "~1.0.1"}] @contains()
	}
}

"refuses a range on the vela installer, which pulls an OCI chart by exact version": test.#AddonRender & _substrate & {
	parameter: version: "~1.0.1"
	expect: error:      =~"version ~1.0.1 is a range, and the vela installer pulls an OCI chart by its exact version: give one"
}

"refuses a 2.x chart, for which it has no definitions": test.#AddonRender & _substrate & {
	parameter: version: "2.0.0"
	expect: error:      =~"version 2.0.0 is major 2: this addon has definitions for major 1"
}

"refuses a chart older than 1.0.0": test.#AddonRender & _substrate & {
	parameter: {version: "0.9.0", installWith: "flux"}
	expect: error: =~"version 0.9.0 is major 0: this addon has definitions for major 1"
}

"refuses values not keyed by chart": test.#AddonRender & _substrate & {
	parameter: values: ateApi: logLevel: "debug"
	expect: error: =~"values is keyed by chart on this addon: ateApi is not one of substrate-crds, substrate-podcert, substrate-atelet, substrate"
}

"refuses releaseName, since kagent and atelet find the releases by name": test.#AddonRender & _substrate & {
	parameter: releaseName: "mine"
	expect: error:          =~#"releaseName names one release, and this addon installs 4 charts"#
}

"values win over a parameter, and change nothing else": test.#AddonRender & _substrate & {
	parameter: {logLevel: "warn", values: substrate: ateApi: logLevel: "debug"}
	expect: components: substrate: properties: values: ateApi: {logLevel: "debug", authorization: bootstrapOwners: [_kagent, _cli]}
}

// Who may call it

"a client that owns but doesn't reach agents": test.#AddonRender & _substrate & {
	parameter: clients: [{namespace: "platform", serviceAccount: "bench", owner: true}]
	expect: components: substrate: properties: values: {
		ateApi: authorization: bootstrapOwners: ["spiffe://cluster.local/ns/platform/sa/bench", _cli]
		atenetRouter: ingressAllowedSPIFFEIDs: []
	}
}

"a client that reaches agents and nothing else": test.#AddonRender & _substrate & {
	parameter: clients: [{namespace: "portal", serviceAccount: "chat", ingress: true}]
	expect: components: substrate: properties: values: {
		ateApi: authorization: bootstrapOwners: [_cli]
		atenetRouter: ingressAllowedSPIFFEIDs: ["spiffe://cluster.local/ns/portal/sa/chat"]
	}
}

"a client's database users reach the signer as postgresClients": test.#AddonRender & _substrate & {
	parameter: clients: [
		{namespace: "kagent", serviceAccount: "kagent-controller", owner: true, ingress: true, databaseUsers: ["kagent_owner_user", "kagent_readwrite_user"]},
		{namespace: "reports", serviceAccount: "reader", databaseUsers: ["reports_user"]},
	]
	expect: components: "substrate-podcert": properties: values: postgresClients: [
		"kagent/kagent-controller=kagent_owner_user,kagent_readwrite_user",
		"reports/reader=reports_user",
	]
}

"cliAccess false leaves kubectl ate's shared account out of the owners": test.#AddonRender & _substrate & {
	parameter: cliAccess: false
	expect: components: substrate: properties: values: ateApi: authorization: bootstrapOwners: [_kagent]
}

"the trust domain reaches every SPIFFE ID": test.#AddonRender & _substrate & {
	parameter: trustDomain: "prod.example.com"
	expect: components: substrate: properties: values: {
		ateApi: authorization: bootstrapOwners: ["spiffe://prod.example.com/ns/kagent/sa/kagent-controller", _cli]
		atenetRouter: ingressAllowedSPIFFEIDs: ["spiffe://prod.example.com/ns/kagent/sa/kagent-controller"]
	}
}

"credentialAccess replaces kagent's default, and an empty list lets no atespace read Secrets": test.#AddonRender & _substrate & {
	parameter: credentialAccess: [{atespace: "team-a", namespaces: ["team-a", "shared-keys"]}]
	expect: components: substrate: properties: values: credentialProvider: namespacePolicies: [{atespace: "team-a", allowedNamespaces: ["team-a", "shared-keys"]}]
}

"an empty credentialAccess": test.#AddonRender & _substrate & {
	parameter: credentialAccess: []
	expect: components: substrate: properties: values: credentialProvider: namespacePolicies: []
}

"refuses a client given nothing": test.#AddonRender & _substrate & {
	parameter: clients: [{namespace: "team-a", serviceAccount: "app"}]
	expect: error: =~"clients: team-a/app is given nothing: set owner, ingress or databaseUsers, or leave it out"
}

"refuses a client with an empty list of database users and nothing else": test.#AddonRender & _substrate & {
	parameter: clients: [{namespace: "team-a", serviceAccount: "app", databaseUsers: []}]
	expect: error: =~"clients: team-a/app is given nothing"
}

"refuses a client listed twice": test.#AddonRender & _substrate & {
	parameter: clients: [{namespace: "team-a", serviceAccount: "app", owner: true}, {namespace: "team-a", serviceAccount: "app", ingress: true}]
	expect: error: =~"clients: team-a/app is listed twice"
}

// Database and snapshots

"an external database's Secrets, roles and schema": test.#AddonRender & _substrate & {
	parameter: database: {provider: "external", ownerSecret: "pg-owner", readWriteSecret: "pg-rw", ownerRole: "ate_owner", readWriteRole: "ate_rw", schema: "ate"}
	expect: components: substrate: properties: values: postgres: {
		ownerConnectionStringSecretRef: {name: "pg-owner", key: "ownerConnectionString"}
		readWriteConnectionStringSecretRef: {name: "pg-rw", key: "readWriteConnectionString"}
		ownerRole:     "ate_owner"
		readWriteRole: "ate_rw"
		schema:        "ate"
	}
}

"client certificates for the database": test.#AddonRender & _substrate & {
	parameter: database: {provider: "external", clientCertificates: true}
	expect: components: substrate: properties: values: postgres: clientCertificates: enabled: true
}

"a bigger bundled RustFS": test.#AddonRender & _substrate & {
	parameter: bundledStorage: "50Gi"
	expect: components: substrate: properties: values: rustfs: storageSize: "50Gi"
}

"snapshots in an S3 bucket, with the nodes' own identity": test.#AddonRender & _substrate & {
	parameter: {objectStore: "s3", s3: {bucket: "agent-snapshots", region: "eu-west-1"}}
	expect: components: {
		substrate: properties: values: {
			rustfs: {enabled: false, storageSize?: _|_}
			ateApi: snapshotLocation: "s3://agent-snapshots/"
		}
		"substrate-atelet": properties: values: objectStore: {backend: "s3", region: "eu-west-1", pathStyle: false, endpoint?: _|_, credentialsSecret?: _|_}
	}
	expect: application: spec: {
		components: [_bootstrap & {properties: {
			env: [{name: "RUSTFS_CHART", value: ""}] @contains()
		}}] @contains()
	}
	expect: plan: scenarios: "bundled-storage": false
}

"snapshots in an S3-compatible store with a credentials Secret": test.#AddonRender & _substrate & {
	parameter: {objectStore: "s3", s3: {bucket: "snaps", region: "us-east-1", endpoint: "https://minio.storage:9000", pathStyle: true, credentialsSecret: "snapshots-s3"}}
	expect: components: "substrate-atelet": properties: values: objectStore: {endpoint: "https://minio.storage:9000", pathStyle: true, credentialsSecret: "snapshots-s3"}
	expect: components: "agent-substrate-bootstrap-access": properties: {
		objects: [{kind: "Role", rules: [_, {resourceNames: ["snapshots-s3"] @contains()}, _]}] @contains()
	}
}

"snapshots in a Google Cloud Storage bucket, moved by a Google service account": test.#AddonRender & _substrate & {
	parameter: {objectStore: "gcs", gcs: {bucket: "agent-snapshots", transferServiceAccount: "snapshots@shop.iam.gserviceaccount.com"}}
	expect: components: {
		substrate: properties: values: {
			rustfs: enabled:                           false
			ateApi: snapshotLocation:                  "gs://agent-snapshots/"
			objectStorePlugin: transferServiceAccount: "snapshots@shop.iam.gserviceaccount.com"
		}
		"substrate-atelet": properties: values: {
			objectStore: {backend: "gcs", credentialsSecret?: _|_, endpoint?: _|_}
			objectStorePlugin: transferServiceAccount: "snapshots@shop.iam.gserviceaccount.com"
		}
	}
}

"refuses a GCS bucket without its transfer service account": test.#AddonRender & _substrate & {
	parameter: {objectStore: "gcs", gcs: bucket: "agent-snapshots"}
	expect: error: =~"transferServiceAccount"
}

"refuses the bundled RustFS's access key in values, without echoing it": test.#AddonRender & _substrate & {
	parameter: values: substrate: rustfs: accessKey: "not-a-real-key"
	expect: error: {
		message: =~"values.substrate.rustfs.accessKey would sit in the addon's Application and Helm release"
		message: !~"not-a-real-key"
	}
}

"refuses the bundled RustFS's secret key in values": test.#AddonRender & _substrate & {
	parameter: values: substrate: rustfs: secretKey: "not-a-real-key"
	expect: error: {
		message: =~"values.substrate.rustfs.secretKey would sit in the addon's Application and Helm release: the bundled RustFS is for trying Agent Substrate with the chart's development keys; for your own keys, use objectStore s3 with a credentialsSecret"
		message: !~"not-a-real-key"
	}
}

"refuses the substrate chart's own atelet": test.#AddonRender & _substrate & {
	parameter: values: substrate: atelet: enabled: true
	expect: error: =~"values.substrate.atelet.enabled: the addon installs atelet as a release of its own, substrate-atelet, which must upgrade ahead of the API server"
}

"takes the substrate chart's atelet left off in values": test.#AddonRender & _substrate & {
	parameter: values: substrate: atelet: enabled: false
	expect: components: substrate: properties: values: atelet: enabled: false
}

// The rest

"preview features replace the default on both atelet and the API server": test.#AddonRender & _substrate & {
	parameter: preview: ["PerTemplateSnapshotLocation", "GoldenEgressPolicy", "ExternalVolumes"]
	expect: components: {
		substrate: properties: values: preview: ["PerTemplateSnapshotLocation", "GoldenEgressPolicy", "ExternalVolumes"]
		"substrate-atelet": properties: values: preview: ["PerTemplateSnapshotLocation", "GoldenEgressPolicy", "ExternalVolumes"]
	}
}

"the nodes' credential provider reaches atelet": test.#AddonRender & _substrate & {
	parameter: imageCredentialProvider: {configPath: "/etc/eks/image-credential-provider/config.json", binDir: "/etc/eks/image-credential-provider"}
	expect: components: "substrate-atelet": properties: values: atelet: {
		imageCredentialProviderConfig: "/etc/eks/image-credential-provider/config.json"
		imageCredentialProviderBinDir: "/etc/eks/image-credential-provider"
	}
}

"an OTLP endpoint reaches the API server and atelet": test.#AddonRender & _substrate & {
	parameter: otlpEndpoint: "http://otel-collector.observability:4317"
	expect: components: {
		substrate: properties: values: otel: endpoint:          "http://otel-collector.observability:4317"
		"substrate-atelet": properties: values: otel: endpoint: "http://otel-collector.observability:4317"
	}
}

"the log level": test.#AddonRender & _substrate & {
	parameter: logLevel: "debug"
	expect: components: substrate: properties: values: ateApi: logLevel: "debug"
}

"a mirror registry and pull Secrets reach every chart and the bootstrap Job": test.#AddonRender & _substrate & {
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror"]}
	expect: components: {
		"substrate-podcert": properties: values: global: {imageRegistry: "registry.example.com", imagePullSecrets: [{name: "mirror"}]}
		"substrate-atelet": properties: values: global: {imageRegistry: "registry.example.com", imagePullSecrets: [{name: "mirror"}]}
		substrate: properties: values: global: {imageRegistry: "registry.example.com", imagePullSecrets: [{name: "mirror"}]}
		"substrate-crds": properties: values: {}
	}
	expect: application: spec: {
		components: [_bootstrap & {
			traits: [_, {properties: {
				operations: [{op: "add", path: "/spec/template/spec/imagePullSecrets", value: [{name: "mirror"}]}] @contains()
			}}]
		}] @contains()
	}
}
