import (
	"encoding/yaml"
	"vela/test"
)

// The docs' examples, word for word.

_exceptionPage: yaml.Unmarshal(#"""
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
	        image: nginx:1.27.3
	    - name: web-accepted
	      type: kubescape/v1alpha1/exception
	      properties:
	        reason: Not reachable from the web tier, and patched in the next base image
	        expiresAt: "2027-03-31T00:00:00Z"
	        components: [web]
	        vulnerabilities:
	          - id: CVE-2024-6387
	            status: not_affected
	            justification: vulnerable_code_not_in_execute_path
	          - id: CVE-2023-44487
	            status: affected
	            actionStatement: Upgrade to nginx 1.27.4 in the next release
	"""#)

"the exception page's component accepts two vulnerabilities for web": test.#ComponentRender & {
	let C = _exceptionPage.spec.components[1]
	definition: C.type
	parameter:  C.properties
	context: {name: C.name, appName: _exceptionPage.metadata.name, namespace: "shop", appNamespace: "shop"}
	expect: output: spec: {
		author:    "shop/shop"
		expiresAt: "2027-03-31T00:00:00Z"
		match: objectSelector: matchExpressions: [{key: "app.oam.dev/component", operator: "In", values: ["web"]}]
		vulnerabilities: [{status: "not_affected"}, {status: "affected"}] @exact()
	}
}

_guidePage: yaml.Unmarshal(#"""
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
	        image: nginx:1.27.3
	    - name: web-accepted
	      type: kubescape/v1alpha1/exception
	      properties:
	        reason: The web tier needs a writable root for its cache, isolated by its NetworkPolicy
	        expiresAt: "2027-06-30T00:00:00Z"
	        components: [web]
	        posture:
	          - control: C-0017
	"""#)

"the guide's exception accepts C-0017 for web": test.#ComponentRender & {
	let C = _guidePage.spec.components[1]
	definition: C.type
	parameter:  C.properties
	context: {name: C.name, appName: _guidePage.metadata.name, namespace: "shop", appNamespace: "shop"}
	expect: output: spec: posture: [{controlID: "C-0017", action: "ignore"}] @exact()
}

_findingsPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: storefront
	  namespace: prod
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: staging
	      type: kubescape/v1alpha1/findings
	      properties:
	        app: storefront
	        component: web
	        namespace: staging
	        failOn: high
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: '$(source.staging.images[0].digest)'
	        ports:
	          - port: 80
	"""#)

_staging: {
	_high: *0 | int
	web: {
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {name: "web", namespace: "staging", labels: {"app.oam.dev/name": "storefront", "app.oam.dev/component": "web"}}
		spec: {
			selector: matchLabels: app: "web"
			template: {metadata: labels: app: "web", spec: containers: [{name: "web", image: "nginx:1.27.3"}]}
		}
	}
	posture: {
		apiVersion: "spdx.softwarecomposition.kubescape.io/v1beta1"
		kind:       "WorkloadConfigurationScanSummary"
		metadata: {name: "deployment-web", namespace: "staging", labels: {"kubescape.io/workload-kind": "Deployment", "kubescape.io/workload-name": "web"}}
		spec: severities: {critical: 0, high: 0, medium: 4, low: 2, unknown: 0}
	}
	vulns: {
		apiVersion: "spdx.softwarecomposition.kubescape.io/v1beta1"
		kind:       "VulnerabilityManifestSummary"
		metadata: {
			name:      "deployment-web-web"
			namespace: "staging"
			labels: {"kubescape.io/workload-kind": "deployment", "kubescape.io/workload-name": "web", "kubescape.io/workload-container-name": "web", "kubescape.io/context": "non-filtered"}
			annotations: {"kubescape.io/image-tag": "docker.io/library/nginx:1.27.3", "kubescape.io/image-id": "docker.io/library/nginx@sha256:2bcabc23b454"}
		}
		spec: severities: {critical: all: 0, high: all: _high, medium: all: 7}
	}
}

"the findings page's source gives production staging's image by digest": test.#SourceExec & {
	let S = _findingsPage.spec.sources[0]
	definition: S.type
	parameter:  S.properties
	crds: ["crds"]
	context: namespace: _findingsPage.metadata.namespace
	resources: [_staging.web, _staging.posture, _staging.vulns]
	expect: output: {
		clean: true
		images: [{digest: "docker.io/library/nginx@sha256:2bcabc23b454"}]
	}
}

"the findings page's source is refused while staging has a high finding": test.#SourceExec & {
	let S = _findingsPage.spec.sources[0]
	let X = _staging & {_high: 2}
	definition: S.type
	parameter:  S.properties
	crds: ["crds"]
	context: namespace: _findingsPage.metadata.namespace
	resources: [X.web, X.posture, X.vulns]
	expect: error: =~"staging/storefront component web has vulnerabilities: 2 high, at or above high"
}
