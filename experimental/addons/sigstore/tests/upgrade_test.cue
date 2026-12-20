import "vela/test"

// vela def test skips upgrade rules that compare a parameter (kubevela#7969), and this addon's version is one: these
// render the move, and the k3d run proves the rules refuse a downgrade.
_u: {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.10.8"
}

"an upgrade with the same chart runs the guard and the verify again, and no migration": test.#AddonRender & _u & {
	parameter: version: "0.10.8"
	expect: application: spec: workflow: {
		steps: [{name: "guard"}, {name: "deploy"}, {name: "verify"}] @contains()
	}
	expect: application: spec: {
		components: [{name: =~"^migrate-(pre|post)-"}] @contains() @not()
	}
}

"an upgrade can't move to a chart this addon hasn't paired": test.#AddonRender & _u & {
	parameter: version: "0.11.0"
	expect: error:      =~"version 0.11.0 is not a policy-controller chart this addon pairs a controller with"
}

"parameter changes on an upgrade reach the chart": test.#AddonRender & _u & {
	parameter: {version: "0.10.8", noMatch: "warn"}
	expect: components: "policy-controller": properties: values: webhook: configData: "no-match-policy": "warn"
}
