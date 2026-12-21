parameter: {
	// +usage=VelaUX chart version: exact, or a range within 1.x at 1.12.0 or later, such as ~1.12.0. A range upgrades VelaUX whenever a newer chart in it is published, hence the exact default. A prerelease, such as 1.13.0-alpha.1, is taken when named exactly. The chart installs the VelaUX image of the same version
	// +ui:label=VelaUX Chart Version
	// +ui:placeholder=1.12.0
	// +ui:optionsFrom=chart:https://kubevela.github.io/charts/velaux
	version: *"1.12.0" | string

	// +usage=Where VelaUX keeps its records: kubeapi, as ConfigMaps in the cluster (the default), or a MongoDB or PostgreSQL database named by dbURLSecret. mysql is accepted for compatibility and refused, as VelaUX 1.12 doesn't start with it
	// +ui:section=Datastore
	// +ui:label=Datastore Type
	// +ui:optionLabel=kubeapi:Kubernetes API
	// +ui:optionLabel=mongodb:MongoDB
	// +ui:optionLabel=mysql:MySQL
	// +ui:optionLabel=postgres:PostgreSQL
	dbType: *"kubeapi" | "mongodb" | "mysql" | "postgres"
	// +usage=For kubeapi, the namespace VelaUX keeps its records in, which the addon makes and keeps when disabled. Default: kubevela. For a database, the database's name
	// +ui:section=Datastore
	// +ui:label=Database
	// +ui:placeholder=kubevela
	database?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=The Secret in vela-system holding the database's connection URL, password and all, such as mongodb://velaux:password@mongodb.db:27017. VelaUX reads it from the pod's environment, so it never reaches the Application, its revisions or the pod's command line. Make it before enabling: kubectl create secret generic velaux-db -n vela-system --from-literal=url=...
	// +ui:section=Datastore
	// +ui:label=Database URL Secret
	// +ui:showWhen=dbType != "kubeapi"
	dbURLSecret?: {
		// +usage=The Secret's name, in vela-system
		// +ui:label=Name
		// +ui:placeholder=velaux-db
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The key holding the URL. Default: url
		// +ui:label=Key
		// +ui:placeholder=url
		key: *"url" | =~"^[-._a-zA-Z0-9]+$"
	}
	// +usage=Kept from the 1.x addon, and not for new installs: the connection URL as a parameter puts its password in the Application, its revisions, the ResourceTracker and the pod's command line. Use dbURLSecret. Refused together with it
	// +ui:hidden
	dbURL?: string

	// +usage=A Secret in vela-system, with the keys username, password (8 to 16 characters, with a letter and a number) and email, that VelaUX makes the first admin from at its first start. Unset, the addon makes velaux-admin there with the user admin and a random password, unless it exists already; read it with kubectl get secret velaux-admin -n vela-system -o jsonpath='{.data.password}' | base64 -d. Either way, nobody can claim the admin from the setup page. A VelaUX that already has users, such as one upgraded from the 1.x addon, keeps them and ignores the Secret
	// +ui:section=Sign-in
	// +ui:label=Admin Secret
	// +ui:placeholder=velaux-admin
	initAdminSecret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	// +usage=Sign in through Dex, applied at every start and then locked in Platform settings; false sets local sign-in the same way. Unset leaves it to Platform settings. Needs publicURL and a Dex connector (vela config create --template dex-connector)
	// +ui:section=Sign-in
	// +ui:label=Single Sign-On
	sso?: bool
	// +usage=With sso, no password sign-in anywhere: Dex holds no passwords and the admin Secret is never used
	// +ui:section=Sign-in
	// +ui:label=Disable Password Sign-in
	disablePasswordLogin?: bool
	// +usage=The address users reach VelaUX at, such as https://velaux.example.com: Dex's issuer and callback are built from it
	// +ui:section=Sign-in
	// +ui:label=Public URL
	// +ui:placeholder=https://velaux.example.com
	publicURL?: =~"^https?://[^\\s/]+(/[^\\s]*)?$"
	// +usage=The address of Dex's Service, which VelaUX proxies /dex to. Unset is the dex addon's, http://dex.vela-system:5556
	// +ui:section=Sign-in
	// +ui:label=Dex Server
	// +ui:placeholder=http://dex.vela-system:5556
	// +ui:requiresAddon=dex
	dexServer?: =~"^https?://[^\\s]+$"
	// +usage=The Secret in vela-system VelaUX writes Dex's config to, and Dex reads it from. Unset is the dex addon's, dex-config
	// +ui:advanced
	// +ui:section=Sign-in
	// +ui:label=Dex Config Secret
	// +ui:placeholder=dex-config
	dexConfigSecret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	// +usage=Identity provider groups whose members hold platform roles, kept in step at every SSO sign-in, such as {"platform-admins": ["admin"]}. Roles given by hand in VelaUX are kept
	// +ui:advanced
	// +ui:section=Sign-in
	// +ui:label=Platform Roles
	platformRoles?: [string]: [...string]

	// +usage=Act as the signed-in user on the cluster, so their RBAC applies to what they do in VelaUX. VelaUX's ServiceAccount may impersonate any user or group, which is cluster-admin in effect: it can still do anything any of them can. False runs every request as the ServiceAccount, bound to cluster-admin. Default: true, where the 1.x addon's was false
	// +ui:section=Access
	// +ui:label=Impersonate Users
	enableImpersonation: *true | bool

	// +usage=A host name VelaUX is served at through an Ingress of the class gatewayDriver names. Unset, VelaUX is reached through its Service only
	// +ui:section=Exposure
	// +ui:label=Domain
	// +ui:placeholder=velaux.example.com
	domain?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	// +usage=The Ingress class serving domain: nginx or traefik
	// +ui:section=Exposure
	// +ui:label=Ingress Class
	// +ui:showWhen=domain
	// +ui:optionLabel=nginx:NGINX
	// +ui:optionLabel=traefik:Traefik
	gatewayDriver: *"nginx" | "traefik"
	// +usage=A TLS Secret in vela-system (tls.crt and tls.key) the Ingress serves domain with, over https
	// +ui:section=Exposure
	// +ui:label=TLS Secret
	// +ui:showWhen=domain
	// +ui:placeholder=velaux-tls
	secretName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
	// +usage=The Service's type. NodePort and LoadBalancer serve VelaUX outside the cluster, its sign-in page included
	// +ui:section=Exposure
	// +ui:label=Service Type
	serviceType: *"ClusterIP" | "NodePort" | "LoadBalancer"
	// +usage=The node port with serviceType NodePort, from 30000 to 32767. Default: 30000
	// +ui:section=Exposure
	// +ui:label=Node Port
	// +ui:showWhen=serviceType == "NodePort"
	nodePort: *30000 | int & >=30000 & <=32767
	// +usage=Also serve https on port 8443, from the Secret velaux-server-tls in vela-system: tls.crt and tls.key you put there, or a CA and certificate VelaUX makes there for its Service names. A Global Portal on this cluster joins this hub at https://velaux-server.vela-system.svc:8443, trusting the Secret's ca.crt
	// +ui:advanced
	// +ui:section=Exposure
	// +ui:label=Serve HTTPS
	serviceTLS: *false | bool

	// +usage=Join the Global Portal on this cluster (the velaux-portal addon with localHub) with no admin step: the hub serves https (as serviceTLS) and joins with the token the portal writes, trusting its certificate's CA. Enable the two addons in either order; portal is then not needed
	// +ui:advanced
	// +ui:section=Portal
	// +ui:label=Join the Portal on This Cluster
	joinLocalPortal: *false | bool
	// +usage=The name this hub joins the Global Portal on this cluster as, with joinLocalPortal. Matches the velaux-portal addon's localHubName
	// +ui:advanced
	// +ui:section=Portal
	// +ui:label=Local Hub Name
	// +ui:showWhen=joinLocalPortal
	localHubName: *"local" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Join a Global Portal (the velaux-portal addon) when this hub starts. The join token, from the portal's Manage Hubs page, is read from the Secret named joinTokenSecret, key token
	// +ui:advanced
	// +ui:section=Portal
	// +ui:label=Join a Portal
	portal?: {
		// +usage=The portal's address: https, with no path
		// +ui:label=Portal URL
		// +ui:placeholder=https://portal.example.com
		url: =~"^https://[^\\s/]+$"
		// +usage=This hub's name in the portal
		// +ui:label=Hub Name
		// +ui:placeholder=eu-1
		hubName: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Where the portal reaches this hub's VelaUX: https, with no path
		// +ui:label=Hub URL
		// +ui:placeholder=https://velaux-eu-1.example.com
		hubURL: =~"^https://[^\\s/]+$"
		// +usage=This hub's display name in the portal
		// +ui:label=Hub Alias
		hubAlias?: string
		// +usage=This hub's labels in the portal, such as region or env
		// +ui:label=Hub Labels
		hubLabels?: [string]: string
		// +usage=The networks (CIDRs) the key this hub makes for the portal may be used from: the portal's egress addresses
		// +ui:label=Key Allowed From
		keyAllowedFrom?: [...string]
		// +usage=The Secret in vela-system holding the join token, key token
		// +ui:label=Join Token Secret
		// +ui:placeholder=portal-join
		joinTokenSecret: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=The PEM CA bundle the portal checks this hub's certificate against, if the portal does not already trust its issuer
		// +ui:label=Hub CA Bundle
		// +ui:type=TextArea
		hubCABundle?: string
		// +usage=A Secret in vela-system whose ca.crt the portal's certificate is checked against, such as velaux-portal-server-tls for a Global Portal on this cluster with serviceTLS
		// +ui:label=Portal CA Secret
		portalCASecret?: string
	}
	// +usage=The Global Portal's sign-in connectors whose users this hub takes through it, such as ["okta-eu"], and "local" for the portal's own password users. Anyone else is refused before the hub keeps a record of them. Unset takes everyone the portal signs in
	// +ui:advanced
	// +ui:section=Portal
	// +ui:label=Allowed Connectors
	portalAllowedConnectors?: [...string]
	// +usage=The login provider groups, one of which someone signed in through the Global Portal must be in for this hub to take them, such as ["eu-access"]. Anyone else is refused, and the portal leaves this hub out of what they see. Unset takes anyone
	// +ui:advanced
	// +ui:section=Portal
	// +ui:label=Required Groups
	portalRequiredGroups?: [...string]
	// +usage=Experimental: let the Global Portal's rollouts install addons and modules on this hub. The portal needs the velaux-portal addon's enableRollouts too
	// +ui:advanced
	// +ui:section=Portal
	// +ui:label=Rollouts
	enableRollouts: *false | bool

	// +usage=Providers whose tokens machines sign in with, such as GitHub Actions, a Kubernetes ServiceAccount or Okta, each rule acting as a service account the server makes and grants the permission sets named. Applied at start and every 5 minutes, changed only here; one dropped is removed and its account disabled
	// +ui:advanced
	// +ui:section=Access
	// +ui:label=Token Integrations
	tokenIntegrations: *[] | [...{
		// +usage=The integration's name
		// +ui:label=Name
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Its display name
		// +ui:label=Alias
		alias?: string
		// +usage=The provider: okta, github, kubernetes or oidc
		// +ui:label=Type
		type: "okta" | "github" | "kubernetes" | "oidc"
		// +usage=The tokens' issuer
		// +ui:label=Issuer
		// +ui:placeholder=https://token.actions.githubusercontent.com
		issuer: string
		// +usage=The audience the tokens must carry
		// +ui:label=Audience
		audience: string
		// +usage=Where the issuer's keys are, if not found from the issuer
		// +ui:label=JWKS URL
		jwksURL?: string
		// +usage=A PEM CA bundle the issuer is checked against
		// +ui:label=CA Bundle
		// +ui:type=TextArea
		caBundle?: string
		// +usage=Turn the integration off, keeping its accounts
		// +ui:label=Disabled
		disabled?: bool
		// +usage=Which tokens act as which service account
		// +ui:label=Rules
		rules: [...{
			// +usage=The claims a token must carry, all of them
			// +ui:label=Claims
			claims: [...{
				// +usage=The claim's name
				// +ui:label=Claim
				claim: string
				// +usage=How the value is matched
				// +ui:label=Match
				op: *"equals" | "prefix" | "glob"
				// +usage=The value matched
				// +ui:label=Value
				value: string
			}]
			// +usage=The service account a matching token acts as
			// +ui:label=Account
			account: string
			// +usage=The permission sets the account is granted
			// +ui:label=Permissions
			permissions: [...string]
			// +usage=Labels of the hubs the account may act on, through a Global Portal
			// +ui:label=Hub Labels
			hubLabels?: [...string]
		}]
	}]
	// +usage=Networks (CIDRs) of the proxies in front of VelaUX, whose X-Forwarded-For names the caller a service key's networks are checked against
	// +ui:advanced
	// +ui:section=Access
	// +ui:label=Trusted Proxies
	// +ui:placeholder=10.0.0.0/8
	trustedProxies?: [...=~"^[0-9a-fA-F:.]+/[0-9]+$"]
	// +usage=The longest a service key made on this VelaUX lives, as a Go duration such as 2160h (90 days). Default: 2160h
	// +ui:advanced
	// +ui:section=Access
	// +ui:label=Service Key Lifetime
	// +ui:type=Duration
	serviceKeyLifetime: *"2160h" | =~"^([0-9]+(\\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$"
	// +usage=How often each caller may call and try to sign in, per replica; unset keeps VelaUX's defaults, and 0 is no limit. Each user the Global Portal calls for has their own share
	// +ui:advanced
	// +ui:section=Access
	// +ui:label=Rate Limits
	rateLimits?: {
		// +usage=Calls a second for each signed-in caller. Default: 20
		// +ui:label=Calls
		calls?: number & >=0
		// +usage=Calls each signed-in caller may make at once. Default: 60
		// +ui:label=Call Burst
		callBurst?: int & >=0
		// +usage=Sign-in tries a minute for one name from one address. Default: 5
		// +ui:label=Sign-ins
		signIns?: number & >=0
		// +usage=Sign-in tries at once for one name from one address. Default: 10
		// +ui:label=Sign-in Burst
		signInBurst?: int & >=0
		// +usage=Sign-in tries a minute from one address, for any name. Default: 30
		// +ui:label=Source Sign-ins
		sourceSignIns?: number & >=0
		// +usage=Sign-in tries at once from one address, for any name. Default: 30
		// +ui:label=Source Sign-in Burst
		sourceSignInBurst?: int & >=0
	}

	// +usage=VelaUX replicas. One syncs Applications into VelaUX at a time, by a lease; the others serve. Default: 1
	// +ui:section=Pods
	// +ui:label=Replicas
	replicas: *1 | int & >=1
	// +usage=CPU and memory for VelaUX's server. Default: none set
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Resources
	resources?: {
		// +usage=What the scheduler reserves for the pod
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, such as 256Mi or 1Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most the pod may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores (0.5) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, such as 256Mi or 1Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Run VelaUX only on nodes with these labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Node Selector
	nodeSelector?: [string]: string
	// +usage=Taints VelaUX's pods tolerate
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
	// +usage=Where VelaUX's pods may be scheduled, by node labels
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Affinity
	affinity?: nodeAffinity?: {
		// +usage=Rules a node must meet
		// +ui:label=Required
		requiredDuringSchedulingIgnoredDuringExecution?: nodeSelectorTerms: [...{
			// +usage=Node label requirements, all of which must hold
			// +ui:label=Match Expressions
			matchExpressions: [...{
				// +usage=The node label
				key: string
				// +usage=How the label is compared
				operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
				// +usage=The values, for In, NotIn, Gt and Lt
				values?: [...string]
			}]
		}]
		// +usage=Rules a node should meet, each weighted
		// +ui:label=Preferred
		preferredDuringSchedulingIgnoredDuringExecution?: [...{
			// +usage=How much the rule counts, from 1 to 100
			weight: int & >=1 & <=100
			// +usage=The node label requirements
			preference: matchExpressions: [...{
				// +usage=The node label
				key: string
				// +usage=How the label is compared
				operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
				// +usage=The values, for In, NotIn, Gt and Lt
				values?: [...string]
			}]
		}]
	}
	// +usage=A registry mirror VelaUX's image is pulled through, such as registry.example.com: the image becomes registry.example.com/oamdev/velaux
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com
	repo?: =~"^[^/\\s]+(/[^/\\s]+)*/?$"
	// +usage=Names of Secrets in vela-system to pull VelaUX's image with
	// +ui:advanced
	// +ui:section=Pods
	// +ui:label=Image Pull Secrets
	imagePullSecrets?: [...string]
	// +usage=Kept from the 1.x addon. VelaUX's ServiceAccount, which its RBAC and every cluster's bindings name. Default: kubevela-ux
	// +ui:hidden
	serviceAccountName: *"kubevela-ux" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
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
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: velaux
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
