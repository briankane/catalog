import "vela/test"

// vela def test skips upgrade rules that compare a parameter (kubevela#7969), and this addon's version is one: these
// render the move, and the k3d run proves the rules refuse a downgrade.
_u: {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "1.42.0"
}

"a minor upgrade applies the new release's CRDs first": test.#AddonRender & _u & {
	parameter: version: "1.43.0"
	expect: {
		components: kubescape: properties: chart: version: "1.43.0"
		application: spec: {
			components: [{name: =~"^kubescape-crds-", properties: env: [{}, {value: =~"kubescape-operator-1.43.0/"}, {}]}] @contains()
		}
	}
}

"an upgrade runs the guard and the verify again, and no migration": test.#AddonRender & _u & {
	parameter: version: "1.43.0"
	expect: application: spec: {
		workflow: steps: [{name: "guard"}, {name: "deploy"}, {name: "verify"}] @contains()
		components: [{name: =~"^migrate-(pre|post)-"}] @contains() @not()
	}
}
