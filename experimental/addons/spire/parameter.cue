parameter: {
	// +usage=SPIRE Helm chart version, from the spiffe/helm-charts-hardened repository (0.31.1 runs SPIRE 1.16.0), exact or a range within one 0.x minor such as ~0.31.1: each 0.x minor of the chart can change its values. The spire-crds chart paired with that minor comes with it. A range upgrades SPIRE whenever a newer chart in it is published, hence the exact default. The next minor comes with a new version of this addon
	// +ui:label=SPIRE Chart Version
	// +ui:placeholder=0.31.1
	// +ui:optionsFrom=chart:https://spiffe.github.io/helm-charts-hardened/spire
	version: *"0.31.1" | string
	// +usage=The trust domain every SPIFFE ID is issued under, such as prod.example.com: spiffe://prod.example.com/ns/shop/sa/api. A DNS name in lower case, with no scheme or path. Choose it with care: it can't change on a running install, since every identity and every federation is issued under it. With more than one cluster in clusters, each cluster gets its own, the cluster's name in front: local.prod.example.com
	// +ui:label=Trust Domain
	// +ui:placeholder=prod.example.com
	trustDomain: string
	// +usage=Clusters to install SPIRE on, each its own SPIRE server and trust domain, which federation components then join. Default: the hub alone. More than one needs installWith vela
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Which pods get an identity without a spiffe-id component: labelled, the pods the spire/v1alpha1/workload-api trait marks (the default); all, every pod outside the system namespaces, whether it asks or not; none, only pods a spiffe-id component selects. Either way the identity is the pod's own namespace and ServiceAccount, spiffe://trust-domain/ns/namespace/sa/serviceaccount
	// +ui:label=Default Identity
	// +ui:optionLabel=labelled:Pods the workload-api trait marks
	// +ui:optionLabel=all:Every pod
	// +ui:optionLabel=none:Only pods a spiffe-id component selects
	defaultIdentity: *"labelled" | "all" | "none"
	// +usage=Serve SPIRE's OIDC discovery document and JWKS inside the cluster (spire-spiffe-oidc-discovery-provider in spire-server), for anything that verifies JWT-SVIDs by issuer, such as a cloud's workload identity federation. Not exposed outside the cluster unless you add an Ingress through values
	// +ui:label=OIDC Discovery
	oidcDiscovery: *true | bool
	// +usage=Open the server's bundle endpoint, on the server's Service, so other trust domains can federate with this one through a federation component. Only the public trust bundle is served
	// +ui:label=Federation
	federation: {
		// +usage=Serve the bundle endpoint, with the https_spiffe profile
		// +ui:label=Bundle Endpoint
		enabled: *false | bool
		// +usage=Port the bundle endpoint listens on. Default: 8443
		// +ui:label=Port
		port: *8443 | int & >=1 & <=65535
	}
	// +usage=Where the server keeps its registration entries and attested nodes: sqlite, a file on the server's volume (the default); cloudnativePG, a PostgreSQL cluster in spire-server run by CloudNativePG, with the cloudnative-pg addon enabled first, its password read from the Secret CloudNativePG writes; postgres, a database you run, its password read from a Secret you name. More than one replica needs one of the PostgreSQL choices
	// +ui:label=Datastore
	// +ui:optionLabel=sqlite:SQLite on the server's volume
	// +ui:optionLabel=cloudnativePG:PostgreSQL from CloudNativePG
	// +ui:optionLabel=postgres:PostgreSQL you run
	datastore: *"sqlite" | "cloudnativePG" | "postgres"
	if datastore == "cloudnativePG" {
		// +usage=The PostgreSQL cluster, named spire-db, with a database and owner named spire. Its password stays in the Secret spire-db-app, which the server reads by reference
		// +ui:label=CloudNativePG
		cloudnativePG: {
			// +usage=PostgreSQL instances: one primary, the rest streaming replicas. Default: 1
			// +ui:label=Instances
			instances: *1 | int & >=1 & <=9
			// +usage=Volume size of each instance, such as 1Gi
			// +ui:label=Size
			// +ui:placeholder=1Gi
			size: *"1Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass of the instances' volumes. Default: the cluster's default class
			// +ui:label=Storage Class
			storageClass?: string
		}
	}
	if datastore == "postgres" {
		// +usage=The PostgreSQL database you run
		// +ui:label=PostgreSQL
		postgres: {
			// +usage=The database server's host name
			// +ui:label=Host
			// +ui:placeholder=postgres.db.svc
			host: =~"^[a-zA-Z0-9]([-.a-zA-Z0-9]*[a-zA-Z0-9])?$"
			// +usage=Its port. Default: 5432
			// +ui:label=Port
			port: *5432 | int & >=1 & <=65535
			// +usage=The database. Default: spire
			// +ui:label=Database
			database: *"spire" | =~"^[A-Za-z_][A-Za-z0-9_$-]*$"
			// +usage=The role SPIRE signs in as. Default: spire
			// +ui:label=User
			user: *"spire" | =~"^[A-Za-z_][A-Za-z0-9_$-]*$"
			// +usage=The Secret in spire-server holding the role's password, which the server reads by reference: the password never passes through the addon. Make it before enabling: kubectl create secret generic spire-db -n spire-server --from-literal=password=...
			// +ui:label=Password Secret
			passwordSecret: {
				// +usage=The Secret's name
				// +ui:label=Name
				// +ui:placeholder=spire-db
				name: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
				// +usage=The key holding the password. Default: password
				// +ui:label=Key
				key: *"password" | =~"^[-._a-zA-Z0-9]+$"
			}
			// +usage=How the server checks the database's certificate: verify-full checks it and its host name against rootCASecret's CA, require only encrypts. Default: verify-full
			// +ui:label=TLS Mode
			// +ui:optionLabel=verify-full:Verify the certificate and host
			// +ui:optionLabel=verify-ca:Verify the certificate
			// +ui:optionLabel=require:Encrypt only
			sslMode: *"verify-full" | "verify-ca" | "require"
			// +usage=A Secret in spire-server holding the CA that signed the database's certificate, for verify-full and verify-ca
			// +ui:label=Root CA Secret
			rootCASecret?: {
				// +usage=The Secret's name
				// +ui:label=Name
				name: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
				// +usage=The key holding the CA in PEM. Default: ca.crt
				// +ui:label=Key
				key: *"ca.crt" | =~"^[-._a-zA-Z0-9]+$"
			}
		}
	}
	// +usage=SPIRE server replicas. More than one needs a PostgreSQL datastore, which they share; each keeps its own signing keys. Default: 1
	// +ui:label=Server Replicas
	replicas: *1 | int & >=1 & <=7
	// +usage=Where the server keeps its CA and JWT signing keys: disk, a file on the server's volume in spire-server, which survives a restart; memory, never at rest, so every restart makes a new CA and federated trust domains take the new bundle at their next refresh. A cloud KMS goes through values (the chart's keyManager), with its credentials in a Secret the chart names
	// +ui:label=Key Manager
	// +ui:optionLabel=disk:On the server's volume
	// +ui:optionLabel=memory:In memory only
	keyManager: *"disk" | "memory"
	// +usage=What signs SPIRE's CA: selfSigned, SPIRE's own root (the default); certManager, an existing cert-manager issuer that signs CA certificates, so the trust anchor is cert-manager's and SPIRE holds an intermediate. certManager enables the cert-manager addon first. The addon never makes a root itself
	// +ui:label=Upstream Authority
	// +ui:optionLabel=selfSigned:Self-signed
	// +ui:optionLabel=certManager:A cert-manager issuer
	upstreamAuthority: *"selfSigned" | "certManager"
	if upstreamAuthority == "certManager" {
		// +usage=The cert-manager issuer that signs SPIRE's CA, such as a ClusterIssuer of type ca
		// +ui:label=cert-manager Issuer
		certManager: {
			// +usage=The issuer's name
			// +ui:label=Issuer
			// +ui:placeholder=platform-ca
			issuer: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
			// +usage=ClusterIssuer, or an Issuer in spire-server
			// +ui:label=Kind
			kind: *"ClusterIssuer" | "Issuer"
		}
	}
	// +usage=How long SPIRE's credentials last. The server renews its CA at half its lifetime, and the agents renew SVIDs before they expire
	// +ui:advanced
	// +ui:label=Lifetimes
	ttl: {
		// +usage=The CA's lifetime, as a duration such as 24h. Default: 24h
		// +ui:label=CA
		// +ui:type=Duration
		ca: *"24h" | =~"^([0-9]+(h|m|s))+$"
		// +usage=An X.509-SVID's lifetime, at most half the CA's. Default: 4h
		// +ui:label=X.509-SVID
		// +ui:type=Duration
		x509: *"4h" | =~"^([0-9]+(h|m|s))+$"
		// +usage=A JWT-SVID's lifetime. Default: 1h
		// +ui:label=JWT-SVID
		// +ui:type=Duration
		jwt: *"1h" | =~"^([0-9]+(h|m|s))+$"
	}
	// +usage=The CA's subject. Its common name is the trust domain
	// +ui:advanced
	// +ui:label=CA Subject
	caSubject: {
		// +usage=Two-letter country code. Default: XX, the code for an unnamed country
		// +ui:label=Country
		// +ui:placeholder=XX
		country: *"XX" | =~"^[A-Z]{2}$"
		// +usage=Organization. Default: the trust domain
		// +ui:label=Organization
		organization?: =~"^.{1,64}$"
	}
	// +usage=How the agents check the kubelet they ask about a workload's pod: skip (the chart's default), auto (the kubelet's own certificate, else the API server's CA), hostCert or apiServerCA. Anything but skip stops a process on the node that poses as the kubelet from choosing a workload's selectors
	// +ui:advanced
	// +ui:label=Kubelet Verification
	// +ui:optionLabel=skip:Skip
	// +ui:optionLabel=auto:Auto
	// +ui:optionLabel=hostCert:Kubelet's certificate
	// +ui:optionLabel=apiServerCA:API server's CA
	kubeletVerification: *"skip" | "auto" | "hostCert" | "apiServerCA"
	// +usage=The server's volume, which holds the sqlite datastore and, with keyManager disk, the CA's private key
	// +ui:advanced
	// +ui:label=Server Volume
	persistence: {
		// +usage=Size, such as 1Gi
		// +ui:label=Size
		// +ui:placeholder=1Gi
		size: *"1Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=StorageClass. Default: the cluster's default class
		// +ui:label=Storage Class
		storageClass?: string
	}
	// +usage=Keep the spire-server namespace on disable, with the server's volume (the datastore and, with keyManager disk, the CA key) and a cloudNativePG database, so enabling again keeps every identity and the CA. Off, disabling deletes them: nothing of SPIRE's stays at rest
	// +ui:advanced
	// +ui:label=Keep Data on Disable
	keepDataOnDisable: *false | bool
	// +usage=Serve Prometheus metrics from the server and agents, with PodMonitors for them. Needs the Prometheus operator's CRDs (monitoring.coreos.com) on every cluster in clusters
	// +ui:advanced
	// +ui:label=Monitoring
	// +ui:requiresAddon=prometheus
	monitoring: *false | bool
	// +usage=CPU and memory for the SPIRE server
	// +ui:section=Pods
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
			// +ui:placeholder=128Mi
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
	// +usage=Taints the SPIRE server tolerates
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
	// +usage=Taints the agents and the CSI driver tolerate. They must run on every node a workload with an identity runs on, so tolerate any taint those nodes carry
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Agent Tolerations
	agentTolerations?: [...{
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
	// +usage=Run the SPIRE server only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Where the SPIRE server may run, by node labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Affinity
	affinity?: {
		// +usage=Node affinity
		// +ui:label=Node Affinity
		nodeAffinity?: {
			// +usage=Rules a node must match
			// +ui:label=Required
			requiredDuringSchedulingIgnoredDuringExecution?: nodeSelectorTerms: [...{
				// +usage=Label rules, all of which must match
				// +ui:label=Match Expressions
				matchExpressions?: [...{
					// +usage=Node label key
					key: string
					// +usage=How the label is compared
					operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
					// +usage=Values for In, NotIn, Gt and Lt
					values?: [...string]
				}]
			}]
			// +usage=Rules a node should match, by weight
			// +ui:label=Preferred
			preferredDuringSchedulingIgnoredDuringExecution?: [...{
				// +usage=Weight, 1 to 100
				weight: int & >=1 & <=100
				// +usage=The rule
				preference: matchExpressions?: [...{
					// +usage=Node label key
					key: string
					// +usage=How the label is compared
					operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
					// +usage=Values for In, NotIn, Gt and Lt
					values?: [...string]
				}]
			}]
		}
	}
	// +usage=PriorityClass for the SPIRE server. Default: the chart's, with the agents and CSI driver at system-node-critical
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Priority Class
	priorityClassName?: string
	// +usage=Registry to pull every SPIRE image from instead of ghcr.io, such as a mirror, each keeping its path under it
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets holding the credentials to pull SPIRE's images, in spire-server and spire-system
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]

	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
// +ui:advanced
// +ui:section=Install
// +ui:label=Install the Chart
chartInstall: *true | bool
// +usage=What installs the chart: vela (the built-in helmchart component, the default), flux (a HelmRelease; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Changing it on a running addon hands the release to the new installer in place: the one being left lets go first, so nothing is deleted or restarted
// +ui:advanced
// +ui:section=Install
// +ui:label=Install With
installWith: *"vela" | "flux" | "argo"
// +usage=Helm release to install or take over, if not the addon's own name. Upgrading from an addon that installed through the fluxcd addon, name its release after its namespace and the addon, joined by a hyphen, such as cert-manager-cert-manager for cert-manager in its default namespace. Refused on an addon that installs more than one chart, whose releases keep their charts' names
// +ui:advanced
// +ui:section=Install
// +ui:label=Release Name
releaseName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$" & =~"^.{1,53}$"
// +usage=Install the chart from a mirror of its repository
// +ui:advanced
// +ui:section=Install
// +ui:label=Chart Override
chart?: {
	// +usage=Chart repository to install from instead of the chart's own, such as a mirror
	// +ui:label=Repository URL
	// +ui:placeholder=https://charts.example.com/mirror
	repoURL?: string
}
// +usage=Free-form override of the chart's values, applied over what the parameters above set. On an addon that installs more than one chart, keyed by chart name. Nothing checks them, so use it at your own risk
// +ui:hidden
// +ui:label=Overrides
values?: {...}
	// --- end shared install parameters ---

	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: spire
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations and guards, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
