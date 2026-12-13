// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_petName: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: pet-name
	  namespace: default
	spec:
	  components:
	    - name: pet-name
	      type: terraform/v1alpha1/configuration
	      properties:
	        noCredentials: true
	        source:
	          hcl: |
	            resource "random_pet" "name" {
	              length = 2
	            }
	            resource "random_password" "token" {
	              length = 16
	            }
	            output "name" {
	              value = random_pet.name.id
	            }
	            output "token" {
	              value     = random_password.token.result
	              sensitive = true
	            }
	        connectionSecret: pet-name
	    - name: hello
	      type: webservice
	      dependsOn:
	        - pet-name
	      properties:
	        image: busybox:1.36
	        cmd:
	          - sh
	          - -c
	          - echo "hello, $PET" && sleep 3600
	        env:
	          - name: PET
	            valueFrom:
	              secretKeyRef:
	                name: pet-name
	                key: name
	"""#)

_media: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: media
	  namespace: shop
	spec:
	  components:
	    - name: media-bucket
	      type: terraform/v1alpha1/configuration
	      properties:
	        provider:
	          name: aws
	          namespace: shop
	        region: eu-west-1
	        source:
	          git:
	            url: https://github.com/terraform-aws-modules/terraform-aws-s3-bucket.git
	            ref:
	              tag: v4.6.0
	        variables:
	          bucket: shop-media-eu-west-1
	          force_destroy: true
	        connectionSecret: media-bucket
	"""#)

_cloud: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: cloud
	  namespace: shop
	spec:
	  components:
	    - name: aws
	      type: terraform/v1alpha1/provider
	      properties:
	        cloud: aws
	        region: eu-west-1
	        credentialsSecret:
	          name: aws-creds
	    - name: queue
	      type: terraform/v1alpha1/configuration
	      dependsOn:
	        - aws
	      properties:
	        provider:
	          name: aws
	          namespace: shop
	        source:
	          hcl: |
	            resource "aws_sqs_queue" "orders" {
	              name = "shop-orders"
	            }
	            output "url" {
	              value = aws_sqs_queue.orders.url
	            }
	        connectionSecret: orders-queue
	"""#)

// A component of a page's Application, rendered by its own definition.
_render: {
	_page: _
	_ci:   *0 | int
	_c:    _page.spec.components[_ci]
	definition: *_c.type | string
	context: {name: _c.name, namespace: _page.metadata.namespace, appName: _page.metadata.name}
	parameter: _c.properties
}

"the configuration page's pet name runs with no Provider, writing its outputs to a Secret": test.#ComponentRender & _render & {
	_page: _petName
	expect: output: {
		kind: "Configuration"
		metadata: name: "pet-name"
		spec: {
			inlineCredentials: true
			providerRef?:      _|_
			hcl:               =~"output \"token\""
			writeConnectionSecretToRef: {name: "pet-name", namespace: "default"}
			backend: secretSuffix: "default-pet-name"
		}
	}
}

"the configuration page's hello reads the pet name from that Secret": test.#ComponentRender & _render & {
	_page: _petName
	_ci:   1
	definition: "fixtures/webservice"
	expect: output: spec: template: spec: containers: [{env: [{name: "PET", valueFrom: secretKeyRef: {name: "pet-name", key: "name"}}]}]
}

"the configuration page's bucket comes from the module in git, at its tag, with the aws Provider": test.#ComponentRender & _render & {
	_page: _media
	expect: output: spec: {
		remote: "https://github.com/terraform-aws-modules/terraform-aws-s3-bucket.git"
		gitRef: {tag: "v4.6.0"} @exact()
		providerRef: {name: "aws", namespace: "shop"}
		customRegion: "eu-west-1"
		variable: {bucket: "shop-media-eu-west-1", force_destroy: true} @exact()
		writeConnectionSecretToRef: {name: "media-bucket", namespace: "shop"}
	}
}

"the provider page's Provider reads the Secret made by hand": test.#ComponentRender & _render & {
	_page: _cloud
	expect: output: {
		kind: "Provider"
		metadata: name: "aws"
		spec: {provider: "aws", region: "eu-west-1", credentials: secretRef: {name: "aws-creds", namespace: "shop", key: "credentials"}}
	}
}

"the provider page's queue runs with that Provider": test.#ComponentRender & _render & {
	_page: _cloud
	_ci:   1
	expect: output: spec: {
		providerRef: {name: "aws", namespace: "shop"}
		writeConnectionSecretToRef: {name: "orders-queue", namespace: "shop"}
	}
}
