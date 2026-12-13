import (
	"encoding/json"
)

metadata: {
	scope:       "system"
	name:        "dex-connector"
	alias:       "Dex Connector"
	description: "A connector Dex signs VelaUX's users in through: GitHub, GitLab, Google, LDAP, SAML, OIDC or OAuth 2.0"
	// Anyone who can read Configs reads these: a secret field takes $ and a variable's name, set from a Secret with
	// the addon's connectorSecrets, so the secret itself is never typed in.
	sensitive: false
}

template: {
	// Dex reads rootCAs as a list; a single path is taken as a list of one.
	_oauth: {
		if parameter.oauth != _|_ {
			for k, v in parameter.oauth if k != "rootCAs" {(k): v}
			if parameter.oauth.rootCAs != _|_ {
				if (parameter.oauth.rootCAs & string) != _|_ {rootCAs: [parameter.oauth.rootCAs]}
				if (parameter.oauth.rootCAs & string) == _|_ {rootCAs: parameter.oauth.rootCAs}
			}
		}
	}

	_problems: [
		if parameter.type == "saml" if parameter.saml != _|_ if parameter.saml.ca == _|_ if parameter.saml.caData == _|_ {
			"saml needs ca or caData: the certificate Dex checks the SAML response's signature with"
		},
	]
	validation: $returns: {
		result: len(_problems) == 0
		message: [if len(_problems) > 0 {_problems[0]}, ""][0]
	}

	output: {
		apiVersion: "v1"
		kind:       "Secret"
		metadata: {
			name:      context.name
			namespace: context.namespace
			labels: {
				"config.oam.dev/sub-type": parameter.type
			}
		}
		type: "Opaque"

		if parameter.type == "github" && parameter.github != _|_ {
			stringData: github: json.Marshal(parameter.github)
		}
		if parameter.type == "ldap" && parameter.ldap != _|_ {
			stringData: ldap: json.Marshal(parameter.ldap)
		}
		if parameter.type == "oidc" && parameter.oidc != _|_ {
			stringData: oidc: json.Marshal(parameter.oidc)
		}
		if parameter.type == "gitlab" && parameter.gitlab != _|_ {
			stringData: gitlab: json.Marshal(parameter.gitlab)
		}
		if parameter.type == "saml" && parameter.saml != _|_ {
			stringData: saml: json.Marshal(parameter.saml)
		}
		if parameter.type == "google" && parameter.google != _|_ {
			stringData: google: json.Marshal(parameter.google)
		}
		if parameter.type == "oauth" && parameter.oauth != _|_ {
			stringData: oauth: json.Marshal(_oauth)
		}
	}
	parameter: {
		// +usage=Connector type
		type: *"github" | "ldap" | "gitlab" | "oidc" | "saml" | "google" | "oauth"
		// +usage=GitHub connector
		github?: {
			// +usage=GitHub OAuth app's client ID
			clientID: string
			// +usage=GitHub OAuth app's client secret, or $ and the name of a variable the dex addon's connectorSecrets sets, such as $GITHUB_CLIENT_SECRET
			clientSecret: string
			// +usage=Where GitHub sends users back: VelaUX's address followed by /dex/callback
			redirectURI: string
			// +usage=Organizations a user must belong to, each with the teams that count. A user's teams become their groups, as org:team
			orgs?: [...{
				// +usage=Organization name
				name: string
				// +usage=Teams in it a user must belong to. Leave empty for any member
				teams?: [...string]
			}]
			// +usage=Read every organization and team a user belongs to as their groups, not only those in orgs
			loadAllGroups?: bool
			// +usage=Which of a team's names becomes the group: name, slug, or both
			teamNameField?: "name" | "slug" | "both"
		}
		// +usage=LDAP connector
		ldap?: {
			// +usage=Host and optional port of the LDAP server in the form "host:port".
			host: string
			// +usage=The DN and password for an application service account. The connector uses these credentials to search for users and groups. Not required if the LDAP server provides access for anonymous auth.
			bindDN?: string
			// +usage=The password of the DN, or $ and the name of a variable the dex addon's connectorSecrets sets, such as $LDAP_BIND_PW
			bindPW?: string
			// +usage=Talk to the LDAP server without TLS, in plain text on port 389. Default: false, so TLS is used
			insecureNoSSL: *false | bool
			// +usage=Skip checking the LDAP server's certificate
			insecureSkipVerify?: bool
			// +usage=Connect over plain LDAP and upgrade to TLS with StartTLS, rather than ldaps://
			startTLS?: bool
			// +usage=Path to a trusted root certificate file in Dex's pod. Default: the host's root CAs
			rootCA?: string
			// +usage=Trusted root certificate as base64-encoded PEM, in place of rootCA
			rootCAData?: string
			// +usage=The attribute to display in the provided password prompt. If unset, will display "Username"
			usernamePrompt?: string
			// +usage=User search maps a username and password entered by a user to a LDAP entry.
			userSearch: {
				// +usage=BaseDN to start the search from. It will translate to the query "(&(objectClass=person)(uid=USERNAME))".
				baseDN: string
				// +usage=username attribute used for comparing user entries. This will be translated and combined with the other filter as "(ATTR=USERNAME)".
				username: *"uid" | string
				// +usage=The following three fields are direct mappings of attributes on the user entry. String representation of the user.
				idAttr: *"uid" | string
				// +usage=Attribute to map to Email.
				emailAttr: *"mail" | string
				// +usage=Maps to display name of users. No default value.
				nameAttr: *"uid" | string
				// +usage=Optional filter to apply when searching the directory.
				filter?: string
			}
			// +usage=Group search finds a user's groups, which VelaUX's group mappings read
			groupSearch?: {
				// +usage=BaseDN to start the search from, such as cn=groups,dc=example,dc=org
				baseDN: string
				// +usage=Filter to apply when searching for groups, such as (objectClass=groupOfNames)
				filter?: string
				// +usage=How a group names its members: a user matches when its userAttr equals the group's groupAttr
				userMatchers: [...{
					// +usage=Attribute on the user, such as DN
					userAttr: string
					// +usage=Attribute on the group, such as member
					groupAttr: string
				}]
				// +usage=Attribute holding the group's name
				nameAttr: *"cn" | string
			}
		}
		// +usage=GitLab connector
		gitlab?: {
			// +usage=GitLab's address. Default: https://gitlab.com
			baseURL?: string
			// +usage=GitLab application's ID
			clientID: string
			// +usage=GitLab application's secret, or $ and the name of a variable the dex addon's connectorSecrets sets, such as $GITLAB_CLIENT_SECRET
			clientSecret: string
			// +usage=Where GitLab sends users back: VelaUX's address followed by /dex/callback
			redirectURI: string
			// +usage=Groups a user must belong to. A user's groups become their groups in VelaUX
			groups?: [...string]
		}
		// +usage=OIDC connector
		oidc?: {
			// +usage=Canonical URL of the provider, also used for configuration discovery. This value MUST match the value returned in the provider config discovery. See: https://openid.net/specs/openid-connect-discovery-1_0.html#ProviderConfig
			issuer: string
			// +usage=OIDC client ID
			clientID: string
			// +usage=OIDC client secret, or $ and the name of a variable the dex addon's connectorSecrets sets, such as $OIDC_CLIENT_SECRET
			clientSecret: string
			// +usage=Where the provider sends users back: VelaUX's address followed by /dex/callback
			redirectURI: string
			// +usage=Scopes to request. Default: openid, profile and email. Add groups where the provider needs it asked for
			scopes?: [...string]
			// +usage=Read the groups claim the provider sends, which VelaUX's group mappings read
			insecureEnableGroups?: bool
			// +usage=Ask the provider's userinfo endpoint for claims the ID token leaves out, such as groups
			getUserInfo?: bool
			// +usage=Claims to read in place of the standard ones, where the provider names them differently
			claimMapping?: {
				// +usage=Claim holding the username. Default: preferred_username
				preferred_username?: string
				// +usage=Claim holding the email. Default: email
				email?: string
				// +usage=Claim holding the groups. Default: groups
				groups?: string
			}
		}
		// +usage=Google connector
		google?: {
			// +usage=Google client ID
			clientID: string
			// +usage=Google client secret, or $ and the name of a variable the dex addon's connectorSecrets sets, such as $GOOGLE_CLIENT_SECRET
			clientSecret: string
			// +usage=Where Google sends users back: VelaUX's address followed by /dex/callback
			redirectURI: string
		}
		// +usage=SAML connector
		saml?: {
			// +usage=SSO URL used for POST value.
			ssoURL: string
			// +usage=Path in Dex's pod to the CA that signs the SAML response. Give this or caData
			ca?: string
			// +usage=CA that signs the SAML response, as base64-encoded PEM. Give this or ca
			caData?: string
			// +usage=Where the provider sends users back: VelaUX's address followed by /dex/callback
			redirectURI: string
			// +usage=Name of attributes in the returned assertions to map to ID token claims.
			usernameAttr: string
			// +usage=Email of attributes in the returned assertions to map to ID token claims.
			emailAttr: string
			// +usage=Attribute in the returned assertions holding the user's groups
			groupsAttr?: string
		}
		// +usage=OAuth connector
		oauth?: {
			// +usage=OAuth client ID
			clientID: string
			// +usage=OAuth client secret, or $ and the name of a variable the dex addon's connectorSecrets sets, such as $OAUTH_CLIENT_SECRET
			clientSecret: string
			// +usage=Where the provider sends users back: VelaUX's address followed by /dex/callback
			redirectURI: string
			// +usage=OAuth token URL
			tokenURL: string
			// +usage=OAuth authorization URL
			authorizationURL: string
			// +usage=OAuth user info URL
			userInfoURL: string
			// +usage=Talk to the provider without checking its certificate
			insecureSkipVerify?: bool | *false
			// +usage=Paths in Dex's pod to certificate files to trust when talking to the provider, one or a list
			rootCAs?: string | [...string]
			// +usage=Key in the user info holding the user's ID
			userIDKey?: string | *"username"
			// +usage=Scopes to request from the provider
			scopes?: [...string]
			// +usage=Auth providers return non-standard user identity profile. Use claimMapping to map those user informations to standard claims:
			claimMapping: {
				// +usage=Key holding the user's name
				userNameKey?: string | *"name"
				// +usage=Key holding the preferred username
				preferredUsernameKey?: string | *"username"
				// +usage=Key holding the user's groups
				groupsKey?: string
				// +usage=Key holding the email
				emailKey?: string
				// +usage=Key holding whether the email is verified
				emailVerifiedKey?: string
			}
		}
	}
}
