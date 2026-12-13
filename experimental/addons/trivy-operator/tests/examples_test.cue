// Each case runs the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_scanCheckPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: storefront
	  namespace: shop
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: nginx:1.21
	        ports:
	          - port: 80
	  workflow:
	    steps:
	      - name: deploy
	        type: deploy
	      - name: scan
	        type: trivy-operator/v1alpha1/scan-check
	        timeout: 15m
	        properties:
	          failOn: HIGH
	        outputs:
	          - name: findings
	            valueFrom: message
	      - name: tell-the-team
	        type: notification
	        if: always
	        inputs:
	          - from: findings
	            parameterKey: slack.message.text
	        properties:
	          slack:
	            url:
	              secretRef:
	                name: slack-webhook
	                key: url
	"""#)

_vulnerabilitiesPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: storefront
	  namespace: prod
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: staging
	      type: trivy-operator/v1alpha1/vulnerabilities
	      properties:
	        app: storefront
	        component: web
	        namespace: staging
	        failOn: HIGH
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: '$(source.staging.images[0].repository + "@" + source.staging.images[0].digest)'
	        ports:
	          - port: 80
	"""#)

_digest: "sha256:2bcabc23b45489fb0885d69a06ba1d648aeda973fae7bb981bafbb884165e514"

// _web is storefront's web component in namespace ns: its Pod, and its report with the counts given.
_web: {
	_ns:       string
	_critical: *0 | int
	_high:     *0 | int
	let Owner = {apiVersion: "apps/v1", kind: "ReplicaSet", name: "web-7d9f", uid: "6a4c0e1e-0000-4000-8000-000000000001", controller: true}
	pod: {
		apiVersion: "v1"
		kind:       "Pod"
		metadata: {
			name:      "web-7d9f-x2k4p"
			namespace: _ns
			labels: {"app.oam.dev/name": "storefront", "app.oam.dev/component": "web"}
			ownerReferences: [Owner]
		}
		spec: containers: [{name: "web", image: "nginx:1.21"}]
	}
	report: {
		apiVersion: "aquasecurity.github.io/v1alpha1"
		kind:       "VulnerabilityReport"
		metadata: {
			name:      "replicaset-web-7d9f-web"
			namespace: _ns
			labels: "trivy-operator.container.name": "web"
			ownerReferences: [Owner]
		}
		report: {
			artifact: {repository: "library/nginx", tag: "1.21", digest: _digest}
			os: family: "debian"
			registry: server: "index.docker.io"
			scanner: {name: "Trivy", vendor: "Aqua Security", version: "0.67.2"}
			summary: {criticalCount: _critical, highCount: _high, mediumCount: 0, lowCount: 0, unknownCount: 0}
			updateTimestamp: "2026-12-13T10:00:00Z"
			vulnerabilities: [for i, _ in [0, 0, 0] if i < _high {
				vulnerabilityID: "CVE-2026-200\(i)", severity: "HIGH", resource: "curl", installedVersion: "7.74.0", fixedVersion: "7.74.1"
				title: "a flaw in curl", publishedDate: "2026-01-01T00:00:00Z", lastModifiedDate: "2026-01-01T00:00:00Z"
			}]
		}
	}
}

"the scan-check page's step fails storefront on a HIGH finding, with the message for the notification": test.#WorkflowStepExec & {
	let S = _scanCheckPage.spec.workflow.steps[1]
	definition: S.type
	parameter:  S.properties
	crds: ["crds"]
	context: {appName: _scanCheckPage.metadata.name, namespace: _scanCheckPage.metadata.namespace}
	mocks: "vela/kube": "#Read": {
		$params: value: kind: "Application"
		$returns: value: status: services: [{name: "web", namespace: "shop"}]
	}
	resources: [(_web & {_ns: "shop", _high: 1}).pod, (_web & {_ns: "shop", _high: 1}).report]
	expect: {phase: "failed", message: "web: 1 HIGH in nginx:1.21 (CVE-2026-2000)"}
}

"the scan-check page's step passes storefront with nothing HIGH or worse": test.#WorkflowStepExec & {
	let S = _scanCheckPage.spec.workflow.steps[1]
	definition: S.type
	parameter:  S.properties
	crds: ["crds"]
	context: {appName: _scanCheckPage.metadata.name, namespace: _scanCheckPage.metadata.namespace}
	mocks: "vela/kube": "#Read": {
		$params: value: kind: "Application"
		$returns: value: status: services: [{name: "web", namespace: "shop"}]
	}
	resources: [(_web & {_ns: "shop"}).pod, (_web & {_ns: "shop"}).report]
	expect: {phase: "succeeded", message: "web: no findings at HIGH or above"}
}

"the vulnerabilities page's source gives production staging's image by digest": test.#SourceExec & {
	let S = _vulnerabilitiesPage.spec.sources[0]
	definition: S.type
	parameter:  S.properties
	crds: ["crds"]
	context: namespace: _vulnerabilitiesPage.metadata.namespace
	resources: [(_web & {_ns: "staging"}).pod, (_web & {_ns: "staging"}).report]
	expect: output: {
		clean: true
		images: [{repository: "index.docker.io/library/nginx", digest: _digest}]
	}
}

"the vulnerabilities page's source is refused while staging has a HIGH finding": test.#SourceExec & {
	let S = _vulnerabilitiesPage.spec.sources[0]
	definition: S.type
	parameter:  S.properties
	crds: ["crds"]
	context: namespace: _vulnerabilitiesPage.metadata.namespace
	resources: [(_web & {_ns: "staging", _high: 2}).pod, (_web & {_ns: "staging", _high: 2}).report]
	expect: error: user: ["staging/storefront component web has 2 HIGH, at or above HIGH, in nginx:1.21"]
}

_imageCheckPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: training
	  namespace: ml-team
	spec:
	  components:
	    - name: train
	      type: webservice
	      properties:
	        image: registry.example.com/ml-team/ray:2.61.0-p1
	        imagePullSecrets: [registry-login]
	  workflow:
	    steps:
	      - name: scan
	        type: trivy-operator/v1alpha1/image-check
	        timeout: 20m
	        properties:
	          images: [registry.example.com/ml-team/ray:2.61.0-p1]
	          imagePullSecrets: [registry-login]
	      - name: train
	        type: apply-component
	        properties:
	          component: train
	"""#)

"the image-check page's step makes a suspended CronJob of the training image, with the registry login": test.#WorkflowStepExec & {
	let S = _imageCheckPage.spec.workflow.steps[0]
	definition: S.type
	parameter:  S.properties
	crds: ["crds"]
	context: {appName: _imageCheckPage.metadata.name, namespace: _imageCheckPage.metadata.namespace}
	mocks: "vela/kube": "#Read": {
		$params: value: kind: "Application"
		$returns: value: metadata: uid: "7c1d0e2f-0000-4000-8000-0000000000a2"
	}
	expect: {
		phase:   "running"
		message: "waiting for trivy to scan registry.example.com/ml-team/ray:2.61.0-p1"
		calls: "vela/kube": "#Apply": [{$params: value: {
			kind: "CronJob"
			metadata: namespace: "ml-team"
			spec: {
				suspend: true
				jobTemplate: spec: template: spec: {
					containers: [{name: "image-0", image: "registry.example.com/ml-team/ray:2.61.0-p1"}] @exact()
					imagePullSecrets: [{name: "registry-login"}] @exact()
				}
			}
		}}] @contains()
	}
}
