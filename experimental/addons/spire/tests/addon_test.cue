import "vela/test"

_a: {
	addon: ".."
	parameter: trustDomain: *"hub.vela.test" | string
}

// --- the charts ---

"installs the CRDs chart, then the spire chart after it, both released in spire-mgmt": test.#AddonRender & _a & {
	expect: components: {
		"spire-crds": {
			properties: {
				chart: {source: "spire-crds", repoURL: "https://spiffe.github.io/helm-charts-hardened", version: "0.6.1"}
				release: {name: "spire-crds", namespace: "spire-mgmt"}
				values: {} @exact()
			}
		}
		spire: {
			dependsOn: ["spire-crds"]
			properties: {
				chart: {source: "spire", repoURL: "https://spiffe.github.io/helm-charts-hardened", version: "0.31.1"}
				release: {name: "spire", namespace: "spire-mgmt"}
				healthStatus?: _|_
			}
		}
	}
}

"lays SPIRE out as the chart recommends, with the trust domain, the cluster's name and the CA's subject": test.#AddonRender & _a & {
	expect: components: spire: properties: values: global: {
		spire: {
			trustDomain: "hub.vela.test"
			clusterName: "local"
			caSubject: {country: "XX", organization: "hub.vela.test", commonName: "hub.vela.test"} @exact()
			recommendations: {enabled: true} @exact()
			namespaces: {create: true} @exact()
			persistence?: _|_
			image?:       _|_
		} @exact()
	}
}

"turns off what this addon doesn't offer, and the chart's test identity": test.#AddonRender & _a & {
	expect: components: spire: properties: values: {
		upstream: enabled:                  false
		"tornjak-frontend": enabled:        false
		"spike-keeper": enabled:            false
		"spike-nexus": enabled:             false
		"spike-pilot": enabled:             false
		"spire-identity-exchange": enabled: false
		spiffefs: enabled:                  false
		extraManifests?: _|_
		"spire-server": {
			externalControllerManagers: {enabled: false} @exact()
			controllerManager: {
				identities: clusterSPIFFEIDs: {
					"test-keys": {enabled: false} @exact()
				}
				validatingWebhookConfiguration: {failurePolicy: "Fail"} @exact()
			}
		}
	}
}

"keeps the server's defaults: one replica, sqlite and disk keys on a 1Gi volume, a self-signed CA": test.#AddonRender & _a & {
	expect: components: spire: properties: values: "spire-server": {
		replicaCount:       1
		caTTL:              "24h"
		defaultX509SvidTTL: "4h"
		defaultJwtSvidTTL:  "1h"
		persistence: {size: "1Gi"} @exact()
		keyManager: {disk: enabled: true, memory: enabled: false} @exact()
		federation: {enabled: false, bundleEndpoint: port: 8443} @exact()
		dataStore?:         _|_
		upstreamAuthority?: _|_
		extraVolumes?:      _|_
		resources?:         _|_
		nodeSelector?:      _|_
		tolerations?:       _|_
		affinity?:          _|_
		priorityClassName?: _|_
	}
}

"names every CRD the CRDs chart installs, for the owners check": test.#AddonRender & _a & {
	expect: application: spec: workflow: {
		steps: [{
			name: "install-owners"
			properties: {
				crdNames: ["clusterfederatedtrustdomains.spire.spiffe.io", "clusterspiffeids.spire.spiffe.io", "clusterstaticentries.spire.spiffe.io"] @exact()
			}
		}] @contains()
	}
}

"keeps the CRDs on disable, deleting in dependency order": test.#AddonRender & _a & {
	expect: application: spec: {
		policies: [{
			type: "garbage-collect"
			name: "spire-keep-crds"
			properties: {
				order: "dependency"
				rules: [{selector: {componentNames: ["spire-crds", "spire", "spire-oidc"], resourceTypes: ["CustomResourceDefinition"]}, strategy: "never"}] @exact()
			}
		}] @contains()
	}
}

"checks for another SPIRE, deploys in one step, waits for the agents, then the crate": test.#AddonRender & _a & {
	expect: application: spec: workflow: {
		steps: [
			{name: "install-owners"},
			{name: "guard"},
			{name: "guard-clean-up"},
			{name: "deploy", properties: policies: ["deploy-spire", "spire-install"]},
			{name: "verify"},
			{name: "verify-clean-up"},
			{name: "crate-spire"},
		] @exact()
	}
	expect: application: spec: {
		policies: [{
			type: "override"
			name: "spire-install"
			properties: {
				selector: ["spire-crds", "spire", "spire-oidc", "spire-in-use-guard", "spire-in-use"] @exact()
			}
		}] @contains()
	}
}

"stays on the hub by default": test.#AddonRender & _a & {
	expect: application: spec: {
		policies: [{type: "topology", name: "deploy-spire", properties: clusters: ["local"]}] @contains()
	}
}

"one cluster named keeps the trust domain as given, under that cluster's name": test.#AddonRender & _a & {
	parameter: clusters: ["edge-1"]
	expect: {
		components: spire: properties: values: global: spire: {trustDomain: "hub.vela.test", clusterName: "edge-1"}
		application: spec: {
			policies: [{type: "topology", name: "deploy-spire", properties: clusters: ["edge-1"]}] @contains()
		}
	}
}

"more than one cluster: a SPIRE per cluster, each with its own trust domain, deployed one cluster at a time": test.#AddonRender & _a & {
	parameter: clusters: ["local", "edge-1"]
	expect: application: spec: {
		policies: [
			{type: "topology", name: "deploy-spire", properties: clusters: ["local", "edge-1"]},
			{type: "topology", name: "deploy-spire-local", properties: clusters: ["local"]},
			{type: "topology", name: "deploy-spire-edge-1", properties: clusters: ["edge-1"]},
			{type: "override", name: "spire-values-local", properties: {
				components: [{
					name: "spire"
					properties: values: global: spire: {trustDomain: "local.hub.vela.test", clusterName: "local", caSubject: commonName: "local.hub.vela.test"}
				}, {
					name: "spire-oidc"
					properties: values: global: spire: {trustDomain: "local.hub.vela.test", clusterName: "local"}
				}] @exact()
			}},
			{type: "override", name: "spire-values-edge-1", properties: {
				components: [{
					name: "spire"
					properties: values: global: spire: {trustDomain: "edge-1.hub.vela.test", clusterName: "edge-1", caSubject: commonName: "edge-1.hub.vela.test"}
				}, {
					name: "spire-oidc"
					properties: values: global: spire: {trustDomain: "edge-1.hub.vela.test", clusterName: "edge-1"}
				}] @exact()
			}},
		] @contains()
		workflow: {
			steps: [
				{name: "install-owners"},
				{name: "guard"},
				{name: "guard-clean-up"},
				{name: "deploy-local", properties: policies: ["deploy-spire-local", "spire-install", "spire-values-local"]},
				{name: "deploy-edge-1", properties: policies: ["deploy-spire-edge-1", "spire-install", "spire-values-edge-1"]},
				{name: "verify"},
				{name: "verify-clean-up"},
				{name: "crate-spire"},
			] @exact()
		}
	}
}

"refuses more than one cluster on flux, which can't set a trust domain per cluster": test.#AddonRender & _a & {
	parameter: {clusters: ["local", "edge-1"], installWith: "flux"}
	expect: error: =~"clusters names 2 clusters, each with its own trust domain, which only installWith vela can set per cluster"
}

"refuses attached migrations with more than one cluster": test.#AddonRender & _a & {
	parameter: {clusters: ["local", "edge-1"], migration: attach: ["mine"]}
	expect: error: =~"migration.attach runs one deploy for every cluster"
}

// --- the trust domain ---

"refuses an install with no trust domain": test.#AddonRender & {
	addon: ".."
	// A required parameter left out is incomplete, which the CLI and VelaUX ask for before any render.
	expect: error: =~"non-concrete value string"
}

"refuses a trust domain with a scheme": test.#AddonRender & _a & {
	parameter: trustDomain: "spiffe://hub.vela.test"
	expect: error:          =~"trustDomain spiffe://hub.vela.test is not a trust domain"
}

"refuses a trust domain in upper case": test.#AddonRender & _a & {
	parameter: trustDomain: "Hub.Vela.Test"
	expect: error:          =~"is not a trust domain: a DNS name in lower case"
}

"refuses a trust domain with a path": test.#AddonRender & _a & {
	parameter: trustDomain: "hub.vela.test/ns"
	expect: error:          =~"with no scheme, port or path"
}

"refuses the chart's placeholder trust domain": test.#AddonRender & _a & {
	parameter: trustDomain: "example.org"
	expect: error:          =~"trustDomain example.org is the chart's placeholder"
}

"refuses a change of trust domain on a running install": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: trustDomain: "old.vela.test"
	expect: error:                   =~"trustDomain can't change from old.vela.test to hub.vela.test: every SPIFFE ID and every federation is issued under it"
}

"takes an upgrade that keeps the trust domain": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: trustDomain: "hub.vela.test"
	expect: components: spire: properties: values: global: spire: trustDomain: "hub.vela.test"
}

// --- the default identity ---

"gives the default identity to the pods the workload-api trait marks": test.#AddonRender & _a & {
	expect: components: spire: properties: values: "spire-server": controllerManager: identities: clusterSPIFFEIDs: {
		default: {
			podSelector: {matchLabels: {"spire.oam.dev/workload-api": "true"} @exact()} @exact()
		} @exact()
	}
}

"defaultIdentity all leaves the chart's every-pod identity": test.#AddonRender & _a & {
	parameter: defaultIdentity: "all"
	expect: components: spire: properties: values: "spire-server": controllerManager: identities: clusterSPIFFEIDs: {
		"test-keys": enabled: false
		default?: _|_
	}
}

"defaultIdentity none turns the default identity off": test.#AddonRender & _a & {
	parameter: defaultIdentity: "none"
	expect: components: spire: properties: values: "spire-server": controllerManager: identities: clusterSPIFFEIDs: {
		default: {enabled: false} @exact()
	}
}

// --- the datastore ---

"a datastore of your own, its password read from your Secret by reference": test.#AddonRender & _a & {
	parameter: {datastore: "postgres", postgres: {host: "pg.db.svc", passwordSecret: name: "spire-db", rootCASecret: name: "pg-ca"}}
	expect: components: spire: properties: values: "spire-server": {
		dataStore: {
			sql: {
				databaseType: "postgres"
				host:         "pg.db.svc"
				port:         5432
				databaseName: "spire"
				username:     "spire"
				externalSecret: {enabled: true, name: "spire-db", key: "password"} @exact()
				options: [{sslmode: "verify-full"}] @exact()
				rootCAPath: "/run/spire/db-ca/ca.crt"
				password?:  _|_
			} @exact()
		}
		extraVolumes: [{name: "db-ca", secret: {secretName: "pg-ca", items: [{key: "ca.crt", path: "ca.crt"}]}}] @exact()
		extraVolumeMounts: [{name: "db-ca", mountPath: "/run/spire/db-ca", readOnly: true}] @exact()
	}
}

"a datastore of your own with no CA mounts none": test.#AddonRender & _a & {
	parameter: {datastore: "postgres", postgres: {host: "pg.db.svc", passwordSecret: name: "spire-db", sslMode: "require"}}
	expect: components: spire: properties: values: "spire-server": {
		dataStore: sql: {options: [{sslmode: "require"}], rootCAPath?: _|_}
		extraVolumes?: _|_
	}
}

"cloudnativePG: a PostgreSQL cluster released with the chart, the server pointed at it, the password left in CloudNativePG's Secret": test.#AddonRender & _a & {
	parameter: {datastore: "cloudnativePG", cloudnativePG: {instances: 2, size: "2Gi", storageClass: "fast"}, replicas: 2}
	expect: {
		components: spire: properties: values: {
			extraManifests: [{
				apiVersion: "postgresql.cnpg.io/v1"
				kind:       "Cluster"
				metadata: {name: "spire-db", namespace: "spire-server"} @exact()
				spec: {
					instances: 2
					storage: {size: "2Gi", storageClass: "fast"} @exact()
					bootstrap: {
						initdb: {database: "spire", owner: "spire"} @exact()
					}
				} @exact()
			}] @exact()
			"spire-server": {
				replicaCount: 2
				dataStore: sql: {
					databaseType: "postgres"
					host:         "spire-db-rw.spire-server.svc"
					externalSecret: {enabled: true, name: "spire-db-app", key: "password"}
					options: [{sslmode: "verify-full"}]
					rootCAPath: "/run/spire/db-ca/ca.crt"
				}
				extraVolumes: [{name: "db-ca", secret: secretName: "spire-db-ca"}]
			}
		}
		plan: {
			scenarios: cloudnativepg: true
			dependencies: [{name: "cloudnative-pg", version: ">=1.0.0"}] @contains()
		}
	}
}

"sqlite needs no other addon": test.#AddonRender & _a & {
	expect: plan: {
		scenarios: {cloudnativepg: false, "cert-manager-ca": false}
		dependencies: [{name: "cloudnative-pg"}] @contains() @not()
	}
}

"refuses more than one replica on sqlite": test.#AddonRender & _a & {
	parameter: replicas: 2
	expect: error:       =~"replicas 2 needs a datastore the servers share: sqlite is a file on one server's volume"
}

"refuses a database password in values": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": dataStore: sql: password: "hunter2"
	expect: error: =~"dataStore.sql.password would put the database password in the Application"
}

"refuses a read-only database password in values": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": dataStore: sql: readOnly: password: "hunter2"
	expect: error: =~"readOnly.password would put a database password in the Application"
}

// --- keys and the CA ---

"keyManager memory keeps no key at rest": test.#AddonRender & _a & {
	parameter: keyManager: "memory"
	expect: components: spire: properties: values: "spire-server": {
		keyManager: {disk: enabled: false, memory: enabled: true} @exact()
	}
}

"a cert-manager issuer signs SPIRE's CA, and the cert-manager addon comes first": test.#AddonRender & _a & {
	parameter: {upstreamAuthority: "certManager", certManager: issuer: "platform-ca"}
	expect: {
		components: spire: properties: values: "spire-server": {
			upstreamAuthority: {
				certManager: {enabled: true, issuerName: "platform-ca", issuerKind: "ClusterIssuer", rbac: create: true, ca: create: false} @exact()
			} @exact()
		}
		plan: {
			scenarios: "cert-manager-ca": true
			dependencies: [{name: "cert-manager", version: ">=3.0.0"}] @contains()
		}
	}
}

"a namespaced cert-manager Issuer": test.#AddonRender & _a & {
	parameter: {upstreamAuthority: "certManager", certManager: {issuer: "spire-ca", kind: "Issuer"}}
	expect: components: spire: properties: values: "spire-server": upstreamAuthority: certManager: {issuerName: "spire-ca", issuerKind: "Issuer"}
}

"refuses an upstream CA key in values": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": upstreamAuthority: disk: {enabled: true, secret: data: {certificate: "x", key: "y"}}
	expect: error: =~"upstreamAuthority.disk would put an upstream CA's private key in the Application"
}

"refuses a root CA cert-manager would make for this install": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": upstreamAuthority: certManager: ca: create: true
	expect: error: =~"certManager.ca.create would have cert-manager make a ten-year root CA"
}

"refuses a KMS access key in values": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": keyManager: awsKMS: {enabled: true, secretAccessKey: "abc"}
	expect: error: =~"keyManager.awsKMS.secretAccessKey would put a cloud credential in the Application"
}

"refuses an Azure Key Vault secret in values": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": keyManager: azureKeyVault: appSecret: "abc"
	expect: error: =~"keyManager.azureKeyVault.appSecret would put a cloud credential"
}

"refuses a GCP service account key in values": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": keyManager: gcpKMS: serviceAccountKey: json: {type: "service_account"}
	expect: error: =~"keyManager.gcpKMS.serviceAccountKey.json would put a cloud credential"
}

"takes a KMS through values, with its credentials in an existing Secret": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": keyManager: gcpKMS: {enabled: true, serviceAccountKey: existingSecret: "gcp-kms"}
	expect: components: spire: properties: values: "spire-server": keyManager: gcpKMS: serviceAccountKey: existingSecret: "gcp-kms"
}

"refuses another cluster's kubeconfig in values": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": kubeConfigs: other: kubeConfigBase64: "YQ=="
	expect: error: =~"kubeConfigs would put another cluster's credentials in the Application"
}

"refuses external controller managers in values": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": externalControllerManagers: enabled: true
	expect: error: =~"externalControllerManagers needs a kubeconfig for each other cluster"
}

"refuses a Secret in extraManifests": test.#AddonRender & _a & {
	parameter: values: spire: extraManifests: [{apiVersion: "v1", kind: "Secret", metadata: name: "x"}]
	expect: error: =~"values.spire.extraManifests holds a Secret"
}

"values win over a parameter they override": test.#AddonRender & _a & {
	parameter: values: spire: "spire-server": caTTL: "48h"
	expect: components: spire: properties: values: "spire-server": {caTTL: "48h", defaultX509SvidTTL: "4h"}
}

// --- lifetimes, OIDC, federation ---

"sets each lifetime": test.#AddonRender & _a & {
	parameter: ttl: {ca: "48h", x509: "1h30m", jwt: "5m"}
	expect: components: spire: properties: values: "spire-server": {caTTL: "48h", defaultX509SvidTTL: "1h30m", defaultJwtSvidTTL: "5m"}
}

"refuses an X.509-SVID that outlives half the CA": test.#AddonRender & _a & {
	parameter: ttl: {ca: "24h", x509: "12h1m"}
	expect: error: =~"ttl.x509 12h1m is more than half ttl.ca 24h"
}

"takes an X.509-SVID of exactly half the CA": test.#AddonRender & _a & {
	parameter: ttl: {ca: "24h", x509: "12h"}
	expect: components: spire: properties: values: "spire-server": defaultX509SvidTTL: "12h"
}

"refuses a lifetime that isn't a duration": test.#AddonRender & _a & {
	parameter: ttl: ca: "1d"
	expect: error: =~"1d"
}

"serves OIDC discovery in the cluster by default, as a release of its own after spire": test.#AddonRender & _a & {
	expect: components: {
		spire: properties: values: {
			"spiffe-oidc-discovery-provider": {enabled: false} @exact()
			"spire-server": controllerManager: identities: clusterSPIFFEIDs: "oidc-discovery-provider": {
				enabled: true
				type:    "raw"
				podSelector: {
					matchLabels: {release: "spire-oidc", "release-namespace": "spire-mgmt", component: "oidc-discovery-provider"} @exact()
				}
				namespaceSelector: {
					matchExpressions: [{key: "kubernetes.io/metadata.name", operator: "In", values: ["spire-oidc"]}] @exact()
				}
			}
		}
		"spire-oidc": {
			dependsOn: ["spire"] @exact()
			properties: {
				chart: source: "spire"
				release: {name: "spire-oidc", namespace: "spire-mgmt"}
				values: {
					global: spire: {
						trustDomain: "hub.vela.test"
						clusterName: "local"
						namespaces: {create: false, server: {name: "spire-oidc", create: true}, system: {create: false}} @exact()
					}
					"spire-server": {enabled: false} @exact()
					"spire-agent": {enabled: false} @exact()
					"spiffe-csi-driver": {enabled: false} @exact()
					"spiffe-oidc-discovery-provider": {enabled: true, fullnameOverride: "spire-spiffe-oidc-discovery-provider"} @exact()
				}
			}
		}
	}
}

"oidcDiscovery false turns it off": test.#AddonRender & _a & {
	parameter: oidcDiscovery: false
	expect: {
		components: {
			"spire-oidc"?: _|_
			spire: properties: values: "spire-server": controllerManager: identities: clusterSPIFFEIDs: "oidc-discovery-provider": enabled: false
		}
	}
}

"refuses values for the OIDC release beyond its provider": test.#AddonRender & _a & {
	parameter: values: "spire-oidc": "spire-server": enabled: true
	expect: error: =~"values.spire-oidc may set spiffe-oidc-discovery-provider alone: the spire-oidc release runs the OIDC discovery provider and nothing else"
}

"values for the OIDC provider reach its release": test.#AddonRender & _a & {
	parameter: values: "spire-oidc": "spiffe-oidc-discovery-provider": replicaCount: 2
	expect: components: "spire-oidc": properties: values: "spiffe-oidc-discovery-provider": replicaCount: 2
}

"federation opens the bundle endpoint on its port": test.#AddonRender & _a & {
	parameter: federation: {enabled: true, port: 9443}
	expect: components: spire: properties: values: "spire-server": federation: {enabled: true, bundleEndpoint: port: 9443}
}

"kubelet verification as set": test.#AddonRender & _a & {
	parameter: kubeletVerification: "auto"
	expect: components: spire: properties: values: "spire-agent": workloadAttestors: k8s: verification: type: "auto"
}

"sets the CA's country and organization": test.#AddonRender & _a & {
	parameter: caSubject: {country: "IE", organization: "Acme"}
	expect: components: spire: properties: values: global: spire: caSubject: {country: "IE", organization: "Acme", commonName: "hub.vela.test"}
}

"refuses a country that isn't two letters": test.#AddonRender & _a & {
	parameter: caSubject: country: "Ireland"
	expect: error: =~"Ireland"
}

// --- disable ---

"keepDataOnDisable keeps the server's namespace, by annotation and, on vela, by rule": test.#AddonRender & _a & {
	parameter: keepDataOnDisable: true
	expect: {
		components: spire: properties: values: global: spire: namespaces: server: {
			annotations: {
				"helm.sh/resource-policy":         "keep"
				"argocd.argoproj.io/sync-options": "Delete=false"
			} @exact()
		}
		application: spec: {
			policies: [{
				type: "garbage-collect"
				name: "spire-keep-data"
				properties: {
					order: "dependency"
					rules: [{selector: {componentNames: ["spire"], resourceTypes: ["Namespace"], resourceNames: ["spire-server"]}, strategy: "never"}] @exact()
				}
			}] @contains()
		}
	}
}

"keepDataOnDisable keeps a CloudNativePG database too": test.#AddonRender & _a & {
	parameter: {keepDataOnDisable: true, datastore: "cloudnativePG"}
	expect: {
		components: spire: properties: values: extraManifests: [{metadata: annotations: "helm.sh/resource-policy": "keep"}]
		application: spec: {
			policies: [{
				name: "spire-keep-data"
				properties: {
					rules: [{}, {selector: {componentNames: ["spire"], resourceTypes: ["Cluster"], resourceNames: ["spire-db"]}, strategy: "never"}] @exact()
				}
			}] @contains()
		}
	}
}

"by default disabling deletes the server's namespace with its volume": test.#AddonRender & _a & {
	expect: {
		components: spire: properties: values: global: spire: namespaces: server?: _|_
		application: spec: {
			policies: [{name: "spire-keep-data"}] @contains() @not()
		}
	}
}

"takes over what an earlier disable kept": test.#AddonRender & _a & {
	expect: application: spec: {
		policies: [{
			type: "take-over"
			name: "spire-take-over-kept"
			properties: {
				rules: [{selector: {componentNames: ["spire"], resourceTypes: ["Namespace", "Cluster"]}}] @exact()
			}
		}] @contains()
	}
}

"refuses deleting the in-use marker while a ClusterSPIFFEID of this install's class exists that the chart didn't make": test.#AddonRender & _a & {
	expect: components: "spire-in-use-guard": {
		dependsOn: ["spire-crds", "spire", "spire-oidc"]
		properties: {
			objects: [{
				kind: "ValidatingAdmissionPolicy"
				metadata: name: "spire-in-use-clusterspiffeids"
				spec: {
					failurePolicy: "Fail"
					paramKind: {apiVersion: "spire.spiffe.io/v1alpha1", kind: "ClusterSPIFFEID"}
					matchConstraints: resourceRules: [{apiGroups: [""], apiVersions: ["v1"], resources: ["configmaps"], operations: ["DELETE"], resourceNames: ["spire-in-use"]}]
					validations: [{
						expression:        "!(has(params.spec.className) && params.spec.className == 'spire-mgmt-spire') || params.metadata.name.startsWith('spire-mgmt-spire-')"
						messageExpression: "'ClusterSPIFFEID ' + params.metadata.name + ' exists: the spire addon still serves it: the workloads it names lose their identity when SPIRE goes. Delete it first, then disable again'"
					}] @exact()
				}
			}, {
				kind: "ValidatingAdmissionPolicyBinding"
				metadata: name: "spire-in-use-clusterspiffeids"
				spec: {
					policyName: "spire-in-use-clusterspiffeids"
					validationActions: ["Deny"]
					paramRef: {selector: {}, parameterNotFoundAction: "Allow"} @exact()
					matchResources: namespaceSelector: matchLabels: "kubernetes.io/metadata.name": "spire-server"
				}
			}, {metadata: name: "spire-in-use-clusterfederatedtrustdomains"}, {metadata: name: "spire-in-use-clusterfederatedtrustdomains"}, {
				metadata: name: "spire-in-use-clusterstaticentries"
				spec: paramKind: kind: "ClusterStaticEntry"
			}, {metadata: name: "spire-in-use-clusterstaticentries"}] @exact()
		}
	}
}

"the marker goes first on disable: it depends on the policies and the charts": test.#AddonRender & _a & {
	expect: components: "spire-in-use": {
		dependsOn: ["spire-in-use-guard", "spire-crds", "spire", "spire-oidc"] @exact()
		properties: {
			objects: [{
				apiVersion: "v1"
				kind:       "ConfigMap"
				metadata: {name: "spire-in-use", namespace: "spire-server"} @exact()
			}] @exact()
		}
	}
}

// The policies' messages are CEL strings in single quotes.
"no policy message holds a quote of its own": test.#AddonRender & _a & {
	expect: components: "spire-in-use-guard": properties: objects: [
		for i in [0, 1, 2] for o in [{spec: validations: [{messageExpression: =~"^'[^']*' \\+ params\\.metadata\\.name \\+ '[^']*'$"}]}, {kind: "ValidatingAdmissionPolicyBinding"}] {o},
	]
}

// --- pods ---

"sets the server's resources, placement and priority": test.#AddonRender & _a & {
	parameter: {
		resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}
		nodeSelector: role: "control"
		tolerations: [{key: "control", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
		priorityClassName: "platform"
	}
	expect: components: spire: properties: values: "spire-server": {
		resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}
		nodeSelector: role: "control"
		tolerations: [{key: "control", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
		priorityClassName: "platform"
	}
}

"agentTolerations reach the agents and the CSI driver, not the server": test.#AddonRender & _a & {
	parameter: agentTolerations: [{operator: "Exists"}]
	expect: components: spire: properties: values: {
		"spire-agent": tolerations: [{operator: "Exists"}]
		"spiffe-csi-driver": tolerations: [{operator: "Exists"}]
		"spire-server": tolerations?: _|_
	}
}

"a mirror registry and pull secrets for every image": test.#AddonRender & _a & {
	parameter: {imageRegistry: "registry.example.com/", imagePullSecrets: ["mirror"]}
	expect: components: spire: properties: values: global: {
		spire: image: registry: "registry.example.com"
		imagePullSecrets: [{name: "mirror"}]
	}
}

"a storage class and size for the server's volume": test.#AddonRender & _a & {
	parameter: persistence: {size: "5Gi", storageClass: "fast"}
	expect: components: spire: properties: values: {
		global: spire: persistence: storageClass: "fast"
		"spire-server": persistence: size: "5Gi"
	}
}

"monitoring turns on the PodMonitors": test.#AddonRender & _a & {
	parameter: monitoring: true
	expect: components: spire: properties: values: {
		"spire-server": telemetry: prometheus: podMonitor: enabled: true
		"spire-agent": telemetry: prometheus: podMonitor: enabled:  true
	}
}

// --- installers ---

"flux: a HelmRelease per chart, spire after spire-crds, and the fluxcd addon first": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: {
		components: spire: properties: {
			objects: [{kind: "HelmRelease", metadata: name: "spire", spec: {releaseName: "spire", targetNamespace: "spire-mgmt", dependsOn: [{name: "spire-crds"}]}}] @contains()
		}
		plan: {
			scenarios: flux: true
			dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		}
	}
}

"argo: an Argo CD Application per chart, and the argocd addon first": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: {
		components: spire: properties: objects: [{kind: "Application", metadata: {name: "spire", namespace: "argocd"}, spec: source: {chart: "spire", targetRevision: "0.31.1"}}]
		plan: {
			scenarios: argo: true
			dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		}
	}
}

"chartInstall false installs the definitions alone": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: {
		components: {
			spire?:                _|_
			"spire-crds"?:         _|_
			"spire-in-use"?:       _|_
			"spire-in-use-guard"?: _|_
		}
		application: spec: {
			components: [{name: "crate-spire"}] @contains()
		}
	}
}

// --- version ---

"a version range within 0.31": test.#AddonRender & _a & {
	parameter: version: "~0.31.1"
	expect: components: {
		spire: properties: chart: version:        "~0.31.1"
		"spire-crds": properties: chart: version: "0.6.1"
	}
}

"refuses a version below 0.31": test.#AddonRender & _a & {
	parameter: version: "0.30.4"
	expect: error:      =~"version 0.30.4 is older than 0.31.0, the oldest this addon supports"
}

"refuses a version range spanning 0.x minors": test.#AddonRender & _a & {
	parameter: version: ">=0.31.0 <0.33.0"
	expect: error:      =~"spans more than one 0.x minor"
}

"refuses a minor this addon has no spire-crds pairing for": test.#AddonRender & _a & {
	parameter: version: "0.32.0"
	expect: error:      =~"version 0.32.0 is not a 0.31 release of the spire chart: this addon pairs the spire-crds chart with 0.31 alone"
}

"refuses a 1.x chart": test.#AddonRender & _a & {
	parameter: version: "1.0.0"
	expect: error:      =~"version 1.0.0 is major 1: this addon has definitions for major 0"
}
