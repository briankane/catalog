parameter: {
	// +usage=Chart version of the four Agent Substrate charts (substrate-crds, substrate-podcert, substrate-atelet and substrate), at 1.0.0 or later, from the kagent-dev fork's OCI registry. The vela installer pulls the charts by exact version. With installWith flux or argo it may be a range within 1.x, such as ~1.0.1, which upgrades Agent Substrate whenever a newer chart in it is published (hence the exact default)
	// +ui:label=Version
	// +ui:placeholder=1.0.1
	version: *"1.0.1" | string
	// +usage=Deploy to the named clusters, each running its own Agent Substrate with its own database. Default: the hub alone (local)
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Workloads that may call Agent Substrate's API, reach the agents it runs, or sign in to its database with a pod certificate, each by its namespace and ServiceAccount. Default: kagent's controller (kagent/kagent-controller) as an owner that reaches agents, which the kagent addon on line 1.x needs. Setting it replaces the default, so list kagent's controller too if you run kagent. Each namespace also needs the label ate.dev/api-access=true
	// +ui:label=Clients
	// +ui:rowKey=namespace
	// +ui:itemLabel=serviceAccount
	clients?: [...{
		// +usage=Namespace the workload runs in
		// +ui:label=Namespace
		// +ui:placeholder=kagent
		namespace: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=ServiceAccount the workload runs as
		// +ui:label=Service Account
		// +ui:placeholder=kagent-controller
		serviceAccount: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		// +usage=Make it a global owner of Agent Substrate's API, which may create and delete atespaces and everything in them
		// +ui:label=Owner
		owner: *false | bool
		// +usage=Let it reach the agents Agent Substrate runs, through its router
		// +ui:label=Reach Agents
		ingress: *false | bool
		// +usage=PostgreSQL users it may get a login certificate for, from the pod-certificate signer, for a database that trusts the signer's postgres CA
		// +ui:advanced
		// +ui:label=Database Users
		databaseUsers?: [...=~"^[a-zA-Z_][a-zA-Z0-9_]*$"]
	}]
	// +usage=Make the shared ate-client ServiceAccount in ate-system a global owner, so kubectl ate works with its default credentials. Whoever can get a token for that ServiceAccount then owns every atespace
	// +ui:advanced
	// +ui:label=kubectl ate Access
	cliAccess: *true | bool
	// +usage=The cluster's trust domain, in the SPIFFE IDs Agent Substrate gives each client from its namespace and ServiceAccount. Default: cluster.local
	// +ui:advanced
	// +ui:label=Trust Domain
	// +ui:placeholder=cluster.local
	trustDomain: *"cluster.local" | =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
	// +usage=Which namespaces' Secrets each atespace's egress gateway may read, to add credentials to an agent's requests on the way out, so the agent never holds them. Default: the kagent atespace may read Secrets in kagent. Setting it replaces the default; an empty list lets no atespace read any
	// +ui:label=Credential Access
	// +ui:rowKey=atespace
	// +ui:itemLabel=atespace
	credentialAccess?: [...{
		// +usage=The atespace, which kagent names for the namespace its agents run in
		// +ui:label=Atespace
		// +ui:placeholder=team-a
		atespace: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Namespaces whose Secrets it may read
		// +ui:label=Namespaces
		namespaces: [...=~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"]
	}]
	// +usage=The PostgreSQL database Agent Substrate keeps atespaces, actors and policies in: an owner role that runs the migrations and a read/write role for every query, each taken by a login user, and the schema the owner role owns. Connection strings and passwords never pass through the addon
	// +ui:label=Database
	database: {
		// +usage=cloudnative-pg, a PostgreSQL cluster in ate-system from the cloudnative-pg addon, which is then enabled with this one, set up and kept by it; or external, one you prepare, whose connection strings the addon reads from two Secrets in ate-system. Default: cloudnative-pg
		// +ui:label=Provider
		// +ui:optionLabel=cloudnative-pg:CloudNativePG
		// +ui:optionLabel=external:External
		provider: *"cloudnative-pg" | "external"
		if provider == "cloudnative-pg" {
			// +usage=PostgreSQL instances: one primary, the rest streaming replicas that take over if it fails. Default: 1
			// +ui:label=Instances
			instances: *1 | int & >=1
			// +usage=Size of each instance's volume. Default: 10Gi
			// +ui:label=Storage Size
			// +ui:type=Memory
			storageSize: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass for the volumes. Default: the cluster's default class
			// +ui:advanced
			// +ui:label=Storage Class
			storageClass?: string
		}
		if provider == "external" {
			// +usage=Secret in ate-system holding the owner login's connection string, under the key ownerConnectionString. Default: substrate-postgres-owner
			// +ui:label=Owner Secret
			// +ui:placeholder=substrate-postgres-owner
			ownerSecret: *"substrate-postgres-owner" | =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
			// +usage=Secret in ate-system holding the read/write login's connection string, under the key readWriteConnectionString. Default: substrate-postgres-readwrite
			// +ui:label=Read/Write Secret
			// +ui:placeholder=substrate-postgres-readwrite
			readWriteSecret: *"substrate-postgres-readwrite" | =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
			// +usage=Sign in with pod certificates for substrate_owner_user and substrate_readwrite_user from the pod-certificate signer, in place of passwords. The database must trust the signer's postgres CA, and the connection strings name the certificate files under /run/postgres.podcert.ate.dev
			// +ui:advanced
			// +ui:label=Client Certificates
			clientCertificates: *false | bool
		}
		// +usage=Role the owner login takes on each connection. Default: substrate_owner
		// +ui:advanced
		// +ui:label=Owner Role
		ownerRole: *"substrate_owner" | =~"^[a-z_][a-z0-9_]{0,57}$"
		// +usage=Role the read/write login takes on each connection. Default: substrate_readwrite
		// +ui:advanced
		// +ui:label=Read/Write Role
		readWriteRole: *"substrate_readwrite" | =~"^[a-z_][a-z0-9_]{0,57}$"
		// +usage=Schema Agent Substrate's tables live in, owned by the owner role. Default: substrate
		// +ui:advanced
		// +ui:label=Schema
		schema: *"substrate" | =~"^[a-z_][a-z0-9_]{0,62}$"
	}
	// +usage=Where idle agents' snapshots are kept: bundled, a RustFS in ate-system with the chart's fixed development keys, for trying it; s3, an S3 bucket; gcs, a Google Cloud Storage bucket
	// +ui:label=Object Store
	// +ui:optionLabel=bundled:Bundled RustFS
	// +ui:optionLabel=s3:S3
	// +ui:optionLabel=gcs:Google Cloud Storage
	objectStore: *"bundled" | "s3" | "gcs"
	if objectStore == "bundled" {
		// +usage=Size of the bundled RustFS's volume. Default: 10Gi
		// +ui:label=RustFS Volume Size
		// +ui:type=Memory
		bundledStorage: *"10Gi" | =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
	}
	if objectStore == "s3" {
		// +usage=The S3 bucket
		// +ui:label=S3
		s3: {
			// +usage=Bucket the snapshots go in
			// +ui:label=Bucket
			// +ui:placeholder=agent-snapshots
			bucket: =~"^[a-z0-9][-.a-z0-9]{1,61}[a-z0-9]$"
			// +usage=The bucket's region
			// +ui:label=Region
			// +ui:placeholder=eu-west-1
			region: =~"^[a-z0-9-]+$"
			// +usage=Endpoint of an S3-compatible store, in place of AWS's for the region
			// +ui:advanced
			// +ui:label=Endpoint
			// +ui:placeholder=https://s3.example.com
			endpoint?: =~"^https?://"
			// +usage=Address the bucket by path rather than by host name, as most S3-compatible stores want
			// +ui:advanced
			// +ui:label=Path Style
			pathStyle: *false | bool
			// +usage=Secret in ate-system with keys AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY. Default: none, so the nodes' own identity is used (IRSA, EKS Pod Identity or the instance role)
			// +ui:label=Credentials Secret
			credentialsSecret?: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$"
		}
	}
	if objectStore == "gcs" {
		// +usage=The Google Cloud Storage bucket, reached with Workload Identity
		// +ui:label=Google Cloud Storage
		gcs: {
			// +usage=Bucket the snapshots go in
			// +ui:label=Bucket
			// +ui:placeholder=agent-snapshots
			bucket: =~"^[a-z0-9][-_.a-z0-9]{1,61}[a-z0-9]$"
			// +usage=Google service account that moves snapshots to and from the bucket
			// +ui:label=Transfer Service Account
			// +ui:placeholder=substrate-snapshots@my-project.iam.gserviceaccount.com
			transferServiceAccount: =~"^[^@\\s]+@[^@\\s]+\\.iam\\.gserviceaccount\\.com$"
		}
	}
	// +usage=Agent Substrate preview features to turn on, on the API server and every atelet. Default: PerTemplateSnapshotLocation and GoldenEgressPolicy, which kagent 1.x needs. Setting it replaces the default. Others include ExternalVolumes, or ALL for every one
	// +ui:advanced
	// +ui:label=Preview Features
	preview?: [...=~"^[A-Za-z]+$"]
	// +usage=The nodes' kubelet credential provider, so atelet can pull agents' images from a private registry. On EKS (AL2023), /etc/eks/image-credential-provider/config.json and /etc/eks/image-credential-provider
	// +ui:advanced
	// +ui:label=Image Credential Provider
	imageCredentialProvider?: {
		// +usage=Path of the kubelet's credential provider config on each node
		// +ui:label=Config Path
		// +ui:placeholder=/etc/eks/image-credential-provider/config.json
		configPath: =~"^/"
		// +usage=Directory of the credential provider binaries on each node
		// +ui:label=Binary Directory
		// +ui:placeholder=/etc/eks/image-credential-provider
		binDir: =~"^/"
	}
	// +usage=Export traces, metrics and logs over OTLP to this collector, from the API server and every atelet
	// +ui:advanced
	// +ui:label=OTLP Endpoint
	// +ui:placeholder=http://otel-collector.observability:4317
	otlpEndpoint?: =~"^https?://"
	// +usage=How much the API server logs
	// +ui:advanced
	// +ui:label=Log Level
	logLevel: *"info" | "debug" | "warn" | "error"
	// +usage=Registry to pull every Agent Substrate image from, such as a mirror, in place of ghcr.io and Docker Hub. Repository paths stay the same
	// +ui:advanced
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	imageRegistry?: string
	// +usage=Secrets in ate-system for pulling Agent Substrate's images
	// +ui:advanced
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// +usage=The Job that makes Agent Substrate's certificate authorities and signing keys in ate-system, once, when they don't exist. It runs kubectl ate from its release
	// +ui:advanced
	// +ui:section=Bootstrap
	// +ui:label=Bootstrap
	bootstrap?: {
		// +usage=Image the Job runs, which needs sh, curl, sha256sum and kubectl. Default: alpine/k8s 1.35.10, pinned by digest
		// +ui:label=Image
		// +ui:placeholder=alpine/k8s:1.35.10
		image?: string
		// +usage=Where to download kubectl ate's release binaries from, such as a mirror of the kagent-dev/substrate release for the chart version. The binaries are checked against the checksums the addon pins
		// +ui:label=kubectl ate URL
		// +ui:placeholder=https://github.com/kagent-dev/substrate/releases/download/v1.0.1
		kubectlAteURL?: =~"^https?://"
	}
	// +usage=Keep Agent Substrate's CRDs, and every worker pool and sandbox config, when the addon is disabled
	// +ui:advanced
	// +ui:label=Keep CRDs
	keepCRDs: *true | bool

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
}
