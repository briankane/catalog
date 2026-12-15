package main

import "strings"

// What the addon puts in Backstage's catalog from files: the Group and Domain entities default to, and the KubeVela
// Application software template with its skeleton.

_orgYAML: """
	apiVersion: backstage.io/v1alpha1
	kind: Group
	metadata:
	  name: kubevela
	  title: KubeVela
	  description: Owns the KubeVela Applications that name no owner of their own.
	spec:
	  type: team
	  children: []
	---
	apiVersion: backstage.io/v1alpha1
	kind: Domain
	metadata:
	  name: kubevela
	  title: KubeVela
	  description: Holds the Systems made from KubeVela Applications that name no domain of their own.
	spec:
	  owner: group:default/kubevela

	"""

// The Application the template writes, for fetch:template's skeleton (#v: "values") and for the run's output
// (#v: "parameters"), so the two never differ.
#AppYAML: {
	#v:  string
	out: """
		apiVersion: core.oam.dev/v1beta1
		kind: Application
		metadata:
		  name: ${{ \(#v).name }}
		  namespace: ${{ \(#v).namespace }}
		  annotations:
		    backstage.oam.dev/owner: ${{ \(#v).owner }}
		spec:
		  components:
		    - name: ${{ \(#v).name }}
		      type: ${{ \(#v).componentType }}
		      properties:
		        image: ${{ \(#v).image }}
		{%- if \(#v).componentType == "webservice" %}
		        ports:
		          - port: ${{ \(#v).port }}
		            expose: true
		{%- endif %}
		      traits:
		        - type: scaler
		          properties:
		            replicas: ${{ \(#v).replicas }}
		        - type: backstage
		          properties:
		            lifecycle: ${{ \(#v).lifecycle }}

		"""
}

_skeletonReadme: """
	# ${{ values.name }}

	A KubeVela Application, written by Backstage's KubeVela Application template.

	Deploy it with `vela up -f app.yaml`, or let Flux or Argo CD deploy it from this repository. Once it runs, it
	shows up in Backstage's catalog by itself.

	"""

_velauxLink: [
	if parameter.velauxURL != _|_ {"""
		      - title: Open in VelaUX
		        url: \(strings.TrimSuffix(parameter.velauxURL, "/"))/applications/${{ parameters.name }}

		"""},
	"",
][0]

_templateYAML: """
	apiVersion: scaffolder.backstage.io/v1beta3
	kind: Template
	metadata:
	  name: kubevela-application
	  title: KubeVela Application
	  description: A new KubeVela Application with one component. Once it runs, it shows up in this catalog by itself.
	  tags:
	    - kubevela
	spec:
	  owner: group:default/kubevela
	  type: service
	  parameters:
	    - title: Application
	      required:
	        - name
	        - namespace
	        - owner
	      properties:
	        name:
	          title: Name
	          type: string
	          description: The Application's name, and its component's
	          pattern: '^[a-z0-9]([-a-z0-9]*[a-z0-9])?$'
	          maxLength: 63
	          ui:autofocus: true
	        namespace:
	          title: Namespace
	          type: string
	          description: The namespace it goes in, which must exist
	          default: default
	          pattern: '^[a-z0-9]([-a-z0-9]*[a-z0-9])?$'
	        owner:
	          title: Owner
	          type: string
	          description: The team or person who owns it
	          ui:field: OwnerPicker
	          ui:options:
	            catalogFilter:
	              kind:
	                - Group
	                - User
	        lifecycle:
	          title: Lifecycle
	          type: string
	          enum:
	            - experimental
	            - production
	            - deprecated
	          default: experimental
	    - title: Component
	      required:
	        - componentType
	        - image
	      properties:
	        componentType:
	          title: Type
	          type: string
	          description: webservice for something that takes requests, worker for something that doesn't
	          enum:
	            - webservice
	            - worker
	          default: webservice
	        image:
	          title: Image
	          type: string
	          description: The container image, such as nginx:1.27
	        port:
	          title: Port
	          type: integer
	          description: The port a webservice listens on
	          default: 8080
	        replicas:
	          title: Replicas
	          type: integer
	          default: 1
	          minimum: 1
	    - title: Repository
	      properties:
	        publish:
	          title: Publish to GitHub
	          type: boolean
	          description: Push the Application to a new GitHub repository. Needs GITHUB_TOKEN in the backstage addon's credentials Secret
	          default: false
	      dependencies:
	        publish:
	          oneOf:
	            - properties:
	                publish:
	                  const: false
	            - properties:
	                publish:
	                  const: true
	                repoUrl:
	                  title: Repository
	                  type: string
	                  ui:field: RepoUrlPicker
	                  ui:options:
	                    allowedHosts:
	                      - github.com
	              required:
	                - repoUrl
	  steps:
	    - id: fetch
	      name: Write the Application
	      action: fetch:template
	      input:
	        url: ./skeleton
	        values:
	          name: ${{ parameters.name }}
	          namespace: ${{ parameters.namespace }}
	          owner: ${{ parameters.owner }}
	          lifecycle: ${{ parameters.lifecycle }}
	          componentType: ${{ parameters.componentType }}
	          image: ${{ parameters.image }}
	          port: ${{ parameters.port }}
	          replicas: ${{ parameters.replicas }}
	    - id: publish
	      name: Publish to GitHub
	      action: publish:github
	      if: ${{ parameters.publish }}
	      input:
	        repoUrl: ${{ parameters.repoUrl }}
	        description: KubeVela Application ${{ parameters.name }}
	        defaultBranch: main
	  output:
	    links:
	      - title: Repository
	        if: ${{ parameters.publish }}
	        url: ${{ steps['publish'].output.remoteUrl }}
	\(_velauxLink)    text:
	      - title: Deploy it
	        content: |
	          Apply it with `vela up -f app.yaml`, or commit it where Flux or Argo CD deploys from. Once it runs, it shows up in this catalog by itself.

	          ```yaml
	\(_indented)
	          ```

	"""

_indented: strings.Join([for l in strings.Split((#AppYAML & {#v: "parameters"}).out, "\n") if l != "" {"          \(l)"}], "\n")
