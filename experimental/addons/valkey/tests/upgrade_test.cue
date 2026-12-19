import "vela/test"

_a: addon: ".."

// vela def test applies no upgrades: rules (kubevela#7969): the refused minor skip and downgrade are proved on k3d.

"a patch upgrade moves the chart and applies that release's CRDs, checking before and after": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: version: "0.5.4"
	parameter: version:          "0.5.5"
	expect: {
		components: "valkey": properties: chart: version: "0.5.5"
		application: spec: components: [{name: =~"^valkey-crds-", properties: env: [_, {name: "CRDS", value: =~"/v0\\.5\\.5/config/crd/bases/hyperspike\\.io_valkeys\\.yaml"}, _]}] @contains()
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}, {name: "crate-valkey"}] @exact()
	}
}

"a new CRDs Job runs for each version, as its name follows the URLs": test.#AddonRender & _a & {
	parameter: version: "0.5.5"
	expect: application: spec: components: [{name: "valkey-crds-f60daf8370"}] @contains() @not()
}

"moving from vela to flux hands the release over in place": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: installWith: "vela"
	parameter: installWith:          "flux"
	expect: plan: scenarios: flux: true
}
