// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/json"
	"encoding/yaml"
	"vela/test"
)

_ex1: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: falco-rules
	  namespace: platform
	spec:
	  components:
	    - name: packages
	      type: falco/v1alpha1/rules
	      properties:
	        lists:
	          - name: package_managers
	            items: [apt, apt-get, apk, yum, dnf, pip]
	        rules:
	          - name: Package manager in container
	            description: Someone installed a package in a running container, rather than in its image
	            condition: spawned_process and container and proc.name in (package_managers)
	            output: Package manager run in a container (command=%proc.cmdline container=%container.name ns=%k8s.ns.name)
	            priority: WARNING
	            tags: [container, mitre_persistence]
	        disable:
	          - Contact K8S API Server From Container
	"""#)

_ex2: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: nginx:1.27
	      traits:
	        - type: falco/v1alpha1/exception
	          properties:
	            rules:
	              - Read sensitive file untrusted
	            processes: [vault-agent]
	"""#)

_ex3: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: nginx:1.27
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	        properties:
	          policies: []
	      - name: soak
	        type: falco/v1alpha1/runtime-check
	        properties:
	          window: 10m
	          failOn: error
	"""#)

"the rules page's example renders: a list, a rule using it and an upstream rule off, after the default rules": test.#ComponentRender & {
	definition: _ex1.spec.components[0].type
	context: {name: _ex1.spec.components[0].name, namespace: _ex1.metadata.namespace, appName: _ex1.metadata.name}
	parameter: _ex1.spec.components[0].properties
	expect: output: {
		metadata: {name: "platform-falco-rules-packages", namespace: "falco"}
		spec: {
			priority: 60
			inlineRules: [
				{required_engine_version: "0.62.0"},
				{required_plugin_versions: [{name: "container", version: "0.4.0"}]},
				{list: "package_managers", items: ["apt", "apt-get", "apk", "yum", "dnf", "pip"]},
				{rule: "Package manager in container", priority: "WARNING", tags: ["container", "mitre_persistence"]},
				{rule: "Contact K8S API Server From Container", enabled: false, override: enabled: "replace"},
			]
		} @exact()
	}
}

"the exception page's example renders: one rule, vault-agent in web's pods": test.#TraitRender & {
	definition: _ex2.spec.components[0].traits[0].type
	context: {name: _ex2.spec.components[0].name, namespace: _ex2.metadata.namespace, appName: _ex2.metadata.name}
	workload: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: name: "web"
		spec: template: spec: containers: [{name: "web", image: _ex2.spec.components[0].properties.image}]
	}
	parameter: _ex2.spec.components[0].traits[0].properties
	expect: outputs: exception: {
		metadata: {name: "shop-shop-web-exception", namespace: "falco"}
		spec: inlineRules: [_, _, {
			rule: "Read sensitive file untrusted"
			exceptions: [{
				name: "vela_shop_shop_web"
				fields: ["k8s.ns.name", "k8s.pod.label[app.oam.dev/name]", "k8s.pod.label[app.oam.dev/component]", "proc.name"]
				values: [["shop", "shop", "web", "vault-agent"]]
			}]
			override: exceptions: "append"
		}]
	}
}

"the runtime-check page's example runs: watching shop for alerts at error or above for 10 minutes": test.#WorkflowStepExec & {
	definition: _ex3.spec.workflow.steps[1].type
	crds: ["crds/applications.yaml"]
	context: {appName: _ex3.metadata.name, namespace: _ex3.metadata.namespace, stepName: _ex3.spec.workflow.steps[1].name}
	parameter: _ex3.spec.workflow.steps[1].properties
	resources: [{
		apiVersion: "core.oam.dev/v1beta1"
		kind:       "Application"
		metadata: {name: "shop", namespace: "shop"}
		spec: components: []
		status: {
			services: [{name: "web", namespace: "shop", healthy: true}]
			workflow: {
				startTime:  "2026-12-15T09:59:00Z"
				mode:       "StepByStep-DAG"
				suspend:    false
				terminated: false
				finished:   false
				steps: [{id: "soak1", name: "soak", type: "falco/v1alpha1/runtime-check", phase: "running", firstExecuteTime: "2026-12-15T10:00:00Z"}]
			}
		}
	}]
	// Prometheus at 10:06, with no alerts.
	mocks: "vela/http": "#HTTPDo": $returns: {statusCode: 200, body: json.Marshal({
		status: "success"
		data: {resultType: "vector", result: [{metric: {}, value: [1797328800 + 360, "0"]}]}
	})
	}
	expect: {
		phase:   "running"
		message: "Watching shop for Falco alerts at error or above: 6m of 10m"
		calls: "vela/http": "#HTTPDo": [{$params: url: =~"priority_raw%3D~%22error%7Ccritical%7Calert%7Cemergency%22"}]
	}
}
