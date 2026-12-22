import "vela/test"

_a: addon: ".."

// vela def test applies no upgrades: rules that compare a parameter (kubevela#7969), so the chart downgrade refusal is
// proved on k3d.

"an upgrade from the 0.0.x addon takes its operator over in place, with no migration Job": test.#AddonRender & _a & {
	previousVersion: "0.0.12"
	expect: {
		components: "cloudshell-operator": {type: "helmchart", properties: values: fullnameOverride: "cloudshell-operator-cloudtty"}
		application: spec: components: [{name: =~"^migrate-"}] @contains() @not()
		application: spec: policies: [{name: "cloudshell-operator-keep-crds"}] @contains()
		application: spec: workflow: steps: [{name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}] @exact()
	}
}

"a later chart patch is a plain upgrade": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: version: "0.5.0"
	parameter: version:          "0.5.1"
	expect: components: "cloudshell-operator": properties: chart: version: "0.5.1"
}

"a move to Flux hands the release over in place": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	previousParameters: installWith: "vela"
	parameter: installWith:          "flux"
	expect: application: spec: policies: [{name: "cloudshell-operator-let-go", type: "garbage-collect", properties: rules: [{selector: {componentNames: ["cloudshell-operator"]}, strategy: "onAppUpdate", propagation: "orphan"}] @contains()}] @contains()
}

// The chart reads its release from the record's output, so the deploy step that applies the chart applies the record.
"an upgrade from the 0.0.x addon deploys the release record with the chart": test.#AddonRender & _a & {
	previousVersion: "0.0.12"
	expect: {
		components: "cloudshell-operator": inputs: [{from: "cloudshell-operator-release"}]
		application: spec: policies: [{name: "cloudshell-deploy", properties: selector: ["cloudshell-operator-migrate"] @contains()}] @contains()
	}
}

"an upgrade within 1.x deploys the release record with the chart": test.#AddonRender & _a & {
	previousVersion: "1.0.0"
	expect: application: spec: policies: [{name: "cloudshell-deploy", properties: selector: ["cloudshell-operator-migrate"] @contains()}] @contains()
}

// Helm upgrades a release only under its own name: objects marked for another release are refused.
"an upgrade from the 0.0.x addon upgrades its Helm release, cloudshell-operator": test.#AddonRender & _a & {
	previousVersion: "0.0.12"
	expect: application: spec: components: [{name: "cloudshell-operator-migrate", properties: objects: [{data: release: "cloudshell-operator"}]}] @contains()
}
