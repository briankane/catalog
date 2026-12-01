parameter: {
	// +usage=Specify the image hub of velaux
	repo?: string
	// +usage=Specify the database type, current support KubeAPI(default), MongoDB, MySQL, Postgres.
	dbType: *"kubeapi" | "mongodb" | "mysql" | "postgres"
	// +usage=Specify the database name, for the kubeapi db type, it represents namespace.
	database?: string
	// +usage=Specify the Database connection URL. it is not used when dbType is "kubeapi", Format reference: https://kubevela.io/docs/reference/addons/velaux/
	dbURL?: string
	// +usage=Specify the domain, if set, ingress will be created if the gateway driver is nginx.
	domain?: string
	// +usage=Specify the name of the certificate cecret, if set, means enable the HTTPs.
	secretName?: string
	// +usage=Specify the gateway type.
	gatewayDriver: *"nginx" | "traefik"
	// +usage=Specify the serviceAccountName for apiserver
	serviceAccountName: *"kubevela-ux" | string
	// +usage=Specify the service type.
	serviceType: *"ClusterIP" | "NodePort" | "LoadBalancer"
	// +usage=Specify the names of imagePullSecret for private image registry, eg. "{a,b,c}"
	imagePullSecrets?: [...string]
	// +usage=Also serve https on port 8443, from the Secret velaux-server-tls in vela-system: tls.crt and tls.key you put there, or a CA and certificate VelaUX makes there for its Service names. A Global Portal on this cluster joins this hub at https://velaux-server.vela-system.svc:8443, trusting the Secret's ca.crt.
	serviceTLS: *false | bool
	// +usage=Join the Global Portal on this cluster (the velaux-portal addon with localHub) with no admin step: the hub serves https (as serviceTLS) and joins with the token the portal writes, trusting its certificate's CA. Enable the two addons in either order; portal is then not needed.
	joinLocalPortal: *false | bool
	// +usage=The name this hub joins the Global Portal on this cluster as, with joinLocalPortal. Matches the velaux-portal addon's localHubName.
	localHubName: *"local" | string
	// +usage=The address of Dex's Service, which VelaUX proxies /dex to. Unset is the dex addon's, http://dex.vela-system:5556.
	dexServer?: string
	// +usage=The Secret in vela-system VelaUX writes Dex's config to, and Dex reads it from. Unset is the dex addon's, dex-config.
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
	nodePort: *30000 | int
	// +usage=Act as the signed-in user on the cluster, so their RBAC applies. The ServiceAccount may impersonate any user or group, so it can still do what any of them can. When false, the ServiceAccount is cluster-admin and every request runs as it.
	enableImpersonation: *true | false
	// +usage=Experimental: let the Global Portal's rollouts install addons and modules on this hub. The portal needs the velaux-portal addon's enableRollouts too.
	enableRollouts: *false | true
	// +usage=Join a Global Portal (the velaux-portal addon) when this hub starts. The join token, from the portal's Manage Hubs page, is read from the Secret named joinTokenSecret, key "token".
	portal?: {
		// +usage=The portal's address: https, with no path.
		url: string
		// +usage=This hub's name in the portal.
		hubName: string
		// +usage=Where the portal reaches this hub's VelaUX: https, with no path.
		hubURL: string
		// +usage=This hub's display name in the portal.
		hubAlias?: string
		// +usage=This hub's labels in the portal, such as region or env.
		hubLabels?: [string]: string
		// +usage=The networks (CIDRs) the key this hub makes for the portal may be used from: the portal's egress addresses.
		keyAllowedFrom?: [...string]
		// +usage=The Secret in vela-system holding the join token.
		joinTokenSecret: string
		// +usage=The PEM CA bundle the portal checks this hub's certificate against, if the portal does not already trust its issuer.
		hubCABundle?: string
		// +usage=A Secret in vela-system whose ca.crt the portal's certificate is checked against, such as velaux-portal-server-tls for a Global Portal on this cluster with serviceTLS.
		portalCASecret?: string
	}
	// +usage=The Global Portal's sign-in connectors whose users this hub takes through it, such as ["okta-eu"], and "local" for the portal's own password users. Anyone else is refused before the hub keeps a record of them. Unset takes everyone the portal signs in.
	portalAllowedConnectors?: [...string]
	// +usage=The login provider groups, one of which someone signed in through the Global Portal must be in for this hub to take them, such as ["eu-access"]. Anyone else is refused, and the portal leaves this hub out of what they see. Unset takes anyone.
	portalRequiredGroups?: [...string]
	// +usage=Networks (CIDRs) of the proxies in front of VelaUX, whose X-Forwarded-For names the caller a service key's networks are checked against.
	trustedProxies?: [...string]
	// +usage=The longest a service key made on this VelaUX lives, as a Go duration such as 2160h (90 days).
	serviceKeyLifetime: *"2160h" | string
	// +usage=How often each caller may call and try to sign in, per replica; unset keeps VelaUX's defaults, and 0 is no limit. Each user the Global Portal calls for has their own share.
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
	// +usage=Sign in through Dex, applied at every start and then locked in Platform settings; false sets local sign-in the same way. Unset leaves it to Platform settings. Needs publicURL and a Dex connector (vela config create --template dex-connector).
	sso?: bool
	// +usage=With sso, no password sign-in anywhere: Dex holds no passwords and the setup page is never offered.
	disablePasswordLogin?: bool
	// +usage=The address users reach VelaUX at, such as https://velaux.example.com: Dex's issuer and callback are built from it.
	publicURL?: string
	// +usage=A Secret in vela-system, with the keys username, password and email, the first admin is made from at the first start. Set, the first visitor cannot set up the admin.
	initAdminSecret?: string
	// +usage=Identity provider groups whose members hold platform roles, kept in step at every SSO sign-in, such as {"platform-admins": ["admin"]}. Roles given by hand in VelaUX are kept.
	platformRoles?: [string]: [...string]
}
