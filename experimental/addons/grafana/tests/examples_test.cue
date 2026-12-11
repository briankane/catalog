import (
	"encoding/yaml"
	"vela/test"
)

_guide: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: node-dashboards
	  namespace: default
	spec:
	  components:
	    - name: node-exporter-full
	      type: grafana-operator/v1alpha1/dashboard
	      properties:
	        source:
	          grafanaCom:
	            id: 1860
	        folder: Nodes
	"""#)

"the guide's dashboard goes to this addon's Grafana, by the label it registers it with": test.#ComponentRender & {
	_c:         _guide.spec.components[0]
	definition: "../../grafana-operator/crates/grafana-operator/v1alpha1/definitions/dashboard"
	context: {name: _c.name, namespace: _guide.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		grafanaCom: id: 1860
		folder: "Nodes"
		instanceSelector: matchLabels: {"addons.oam.dev/grafana": "true"} @exact()
	}
}
