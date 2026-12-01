parameter: {
	// +usage=Specify the image hub of velaux
	repo?: string
	// +usage=Specify the database type, current support KubeAPI(default), MongoDB, MySQL, Postgres.
	dbType: *"kubeapi" | "mongodb" | "mysql" | "postgres"
	// +usage=Specify the database name, for the kubeapi db type, it represents namespace. The portal keeps each hub's key, its signing key, its Dex connectors and its users' sign-ins as Secrets there, so it is never vela-system.
	database?: string & !="vela-system"
	// +usage=Specify the Database connection URL. it is not used when dbType is "kubeapi", Format reference: https://kubevela.io/docs/reference/addons/velaux/
	dbURL?: string
	// +usage=Specify the domain, if set, ingress will be created if the gateway driver is nginx.
	domain?: string
	// +usage=Specify the name of the certificate cecret, if set, means enable the HTTPs.
	secretName?: string
	// +usage=Specify the gateway type.
	gatewayDriver: *"nginx" | "traefik"
	// +usage=Specify the serviceAccountName for the portal
	serviceAccountName: *"kubevela-ux-portal" | string
	// +usage=Specify the service type.
	serviceType: *"ClusterIP" | "NodePort" | "LoadBalancer"
	// +usage=Specify the names of imagePullSecret for private image registry, eg. "{a,b,c}"
	imagePullSecrets?: [...string]
	// +usage=Also serve https on port 8443, from the Secret velaux-portal-server-tls in vela-system: tls.crt and tls.key you put there, or a CA and certificate VelaUX makes there for its Service names. Hubs on this cluster join the portal at https://velaux-portal-server.vela-system.svc:8443, trusting the Secret's ca.crt.
	serviceTLS: *false | bool
	// +usage=Join the velaux addon's hub on this cluster with no admin step: the portal serves https (as serviceTLS) and keeps a join token for the hub in the Secret velaux-local-hub-join until it has joined. Enable the velaux addon with joinLocalPortal, in either order.
	localHub: *false | bool
	// +usage=The name the hub on this cluster joins as, with localHub. Matches the velaux addon's localHubName.
	localHubName: *"local" | string
	// +usage=The address of Dex's Service, which VelaUX proxies /dex to. Unset is the dex addon's, http://dex.vela-system:5556.
	dexServer?: string
	// +usage=The Secret in vela-system the portal writes Dex's config to, and Dex reads it from. Unset is velaux-portal-dex-config, so a hub and a portal on one cluster never share one; a portal signing in through the dex addon names dex-config.
	dexConfigSecret?: string
	// +usage=Providers whose tokens machines sign in with, such as GitHub Actions, a Kubernetes ServiceAccount or Okta, each rule acting as a service account the server makes and grants the permission sets named. Applied at start and every 5 minutes, changed only here; one dropped is removed and its account disabled.
	tokenIntegrations: *[] | [...{
		name:      string
		alias?:    string
		type:      "okta" | "github" | "kubernetes" | "oidc"
		issuer:    string
		audience:  string
		jwksURL?:  string
		caBundle?: string
		disabled?: bool
		rules: [...{
			claims: [...{
				claim: string
				op:    *"equals" | "prefix" | "glob"
				value: string
			}]
			account: string
			permissions: [...string]
			hubLabels?: [...string]
		}]
	}]
	// +usage=Specify the replicas.
	replicas: *1 | int
	// +usage=Specify nodeport. This will be ignored if serviceType is not NodePort.
	nodePort: *30001 | int
	// +usage=Experimental: offer Rollouts, which an admin then switches on in Platform settings. Each hub rolled out to needs the velaux addon's enableRollouts too.
	enableRollouts: *false | true
	// +usage=Networks (CIDRs) of the proxies in front of the portal, whose X-Forwarded-For names the caller a service key's networks are checked against.
	trustedProxies?: [...string]
	// +usage=The longest a service key made on the portal lives, as a Go duration such as 2160h (90 days).
	serviceKeyLifetime: *"2160h" | string
	// +usage=How far through its life, in percent, each hub's key is replaced. Unset keeps VelaUX's default (67).
	hubKeyRenewAt?: int & >=1 & <=99
	// +usage=The MiB of hubs' answers kept for the All Hubs pages, per replica; past it the least recently used go. Unset keeps VelaUX's default (512).
	allHubsCacheSize?: int & >=1
	// +usage=How often each caller may call and try to sign in, per replica; unset keeps VelaUX's defaults, and 0 is no limit.
	rateLimits?: {
		// +usage=Calls a second for each signed-in caller (default 20).
		calls?: number & >=0
		// +usage=Calls each signed-in caller may make at once (default 60).
		callBurst?: int & >=0
		// +usage=Sign-in tries a minute for one name from one address (default 5).
		signIns?: number & >=0
		// +usage=Sign-in tries at once for one name from one address (default 10).
		signInBurst?: int & >=0
		// +usage=Sign-in tries a minute from one address, for any name (default 30).
		sourceSignIns?: number & >=0
		// +usage=Sign-in tries at once from one address, for any name (default 30).
		sourceSignInBurst?: int & >=0
	}
	// +usage=Sign in through Dex, applied at every start and then locked in Platform settings; false sets local sign-in the same way. Unset leaves it to Platform settings. Needs publicURL and a Dex connector: a Secret in the datastore namespace labelled config.oam.dev/type=dex-connector.
	sso?: bool
	// +usage=With sso, no password sign-in anywhere: Dex holds no passwords and the setup page is never offered.
	disablePasswordLogin?: bool
	// +usage=The address users reach the portal at, such as https://portal.example.com: Dex's issuer and callback are built from it.
	publicURL?: string
	// +usage=A Secret in vela-system, with the keys username, password and email, the first admin is made from at the first start. Set, the first visitor cannot set up the admin.
	initAdminSecret?: string
	// +usage=Identity provider groups whose members hold platform roles, kept in step at every SSO sign-in, such as {"platform-admins": ["admin"]}. Roles given by hand in VelaUX are kept.
	platformRoles?: [string]: [...string]
}
