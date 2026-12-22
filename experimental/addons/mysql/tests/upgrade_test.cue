import "vela/test"

_a: addon: ".."

// vela def test applies no upgrades: rules (kubevela#7969): the refused minor skip and downgrade are for a cluster.

"a patch upgrade moves the chart and applies that release's CRDs, checking before and after": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: version: "1.3.0"
	parameter: version:          "1.3.1"
	expect: {
		components: "mysql": properties: chart: version: "1.3.1"
		application: spec: components: [{name: =~"^mysql-crds-", properties: env: [_, {name: "CRDS", value: =~"/v1\\.3\\.1/deploy/crd\\.yaml$"}, _]}] @contains()
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}, {name: "crate-mysql"}] @exact()
	}
}

"moving from vela to flux hands the release over in place": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: installWith: "vela"
	parameter: installWith:          "flux"
	expect: plan: scenarios: flux: true
}
