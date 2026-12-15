// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_fixture: {
	definition: "fixtures/deployment"
	parameter: image: "nginx:1.27-alpine"
}

// docs/index.md
_indexTraits: yaml.Unmarshal(#"""
	traits:
	  - type: backstage
	    properties:
	      type: website
	      owner: group:default/shop-team
	      lifecycle: production
	      links:
	        - url: https://shop.example.com
	          title: Shop
	"""#)

"docs/index.md: the backstage trait in short": test.#ComponentStatus & _fixture & {
	context: {name: "frontend", namespace: "shop"}
	traits: [for t in _indexTraits.traits {definition: "../definitions/\(t.type)", parameter: t.properties}]
	expect: traits: backstage: message: "In Backstage's catalog as website, owner group:default/shop-team, system from the Application"
}

// docs/definitions/backstage.md
_shop: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	  annotations:
	    backstage.oam.dev/owner: shop-team
	spec:
	  components:
	    - name: frontend
	      type: webservice
	      properties:
	        image: nginx:1.27-alpine
	        ports:
	          - port: 80
	            expose: true
	      traits:
	        - type: backstage
	          properties:
	            type: website
	            owner: group:default/shop-team
	            lifecycle: production
	            title: Shop frontend
	            description: The shop's web front end.
	            tags:
	              - shop
	              - web
	            links:
	              - url: https://shop.example.com
	                title: Shop
	                icon: web
	            annotations:
	              github.com/project-slug: acme/shop
	    - name: api
	      type: webservice
	      properties:
	        image: nginx:1.27-alpine
	        ports:
	          - port: 80
	            expose: true
	      dependsOn:
	        - frontend
	"""#)

"docs/definitions/backstage.md: the shop's front end": test.#ComponentStatus & _fixture & {
	context: {name: "frontend", namespace: "shop"}
	traits: [for t in _shop.spec.components[0].traits {definition: "../definitions/\(t.type)", parameter: t.properties}]
	expect: traits: backstage: {
		healthy: true
		message: #"In Backstage's catalog as website "Shop frontend", owner group:default/shop-team, system from the Application"#
	}
}

// docs/definitions/backstage-location.md
_org: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: org-data
	  namespace: platform
	spec:
	  components:
	    - name: org
	      type: webservice
	      properties:
	        image: nginx:1.27-alpine
	      traits:
	        - type: backstage-location
	          properties:
	            targets:
	              - https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-group.yaml
	              - https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-user.yaml
	              - https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-domain.yaml
	"""#)

"docs/definitions/backstage-location.md: the platform team's org files": test.#ComponentStatus & _fixture & {
	context: {name: "org", namespace: "platform"}
	traits: [for t in _org.spec.components[0].traits {definition: "../definitions/\(t.type)", parameter: t.properties}]
	expect: traits: "backstage-location": {
		healthy: true
		message: "Backstage reads 3 catalog files from here, by url"
	}
}

// docs/index.md, Sign-in
_oidc: yaml.Unmarshal(#"""
	image: registry.example.com/platform/backstage:1.4.0
	guestSignIn: false
	credentialKeys: [GITHUB_TOKEN, OIDC_CLIENT_SECRET]
	appConfig:
	  auth:
	    environment: production
	    providers:
	      oidc:
	        production:
	          metadataUrl: https://dex.example.com/dex/.well-known/openid-configuration
	          clientId: backstage
	          clientSecret: ${OIDC_CLIENT_SECRET}
	          prompt: auto
	          signIn:
	            resolvers:
	              - resolver: emailLocalPartMatchingUserEntityName
	"""#)

"docs/index.md: an own image signing in through OIDC": test.#AddonRender & {
	addon:     ".."
	parameter: _oidc
	expect: components: backstage: properties: values: {
		backstage: {
			image: {registry: "registry.example.com", repository: "platform/backstage", tag: "1.4.0"}
			extraEnvVars: [{name: "OIDC_CLIENT_SECRET", valueFrom: secretKeyRef: {name: "backstage-credentials", key: "OIDC_CLIENT_SECRET"}}] @contains()
			appConfig: auth: providers: oidc: production: clientSecret: "${OIDC_CLIENT_SECRET}"
		}
		extraDeploy: [{metadata: name: "backstage-kubevela-config", data: "app-config.kubevela.yaml": =~"dangerouslyAllowOutsideDevelopment: false"}] @contains()
	}
}
