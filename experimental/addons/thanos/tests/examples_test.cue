import (
	"encoding/yaml"
	"vela/test"
)

// The endpoint page's example, word for word.
_endpointPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: fleet-capacity
	  namespace: platform
	  annotations: {app.oam.dev/cel-expressions: "true"}
	spec:
	  sources:
	    - name: thanos
	      type: thanos/v1alpha1/endpoint
	  components:
	    - name: report
	      type: worker
	      properties:
	        image: ghcr.io/example/capacity-report:1.0.0
	        env:
	          - name: PROMETHEUS_URL
	            value: '$(source.thanos.url)'
	  policies:
	    - name: hub
	      type: topology
	      properties: {clusters: ["local"]}
	"""#)

"the endpoint page's source gives Query's URL": test.#SourceExec & {
	_s:         _endpointPage.spec.sources[0]
	definition: _s.type
	context: {name: _s.name, namespace: _endpointPage.metadata.namespace}
	parameter: *_s.properties | {}
	resources: [{
		apiVersion: "v1"
		kind:       "Service"
		metadata: {name: "thanos-query", namespace: "monitoring"}
		spec: ports: [{name: "grpc", port: 10901, targetPort: 10901}, {name: "http", port: 9090, targetPort: 9090}]
	}]
	expect: output: url: "http://thanos-query.monitoring.svc:9090"
}
