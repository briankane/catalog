import "vela/test"

// Upgrade moves, as vela addon upgrade checks them against the version installed before. vela def test records no
// installed version on the addon it fakes (addons.oam.dev/installed-version), so rules keyed on the version parameter
// never apply here: the refusals are pending, and proved on a cluster.

"1.0 to 1.1 is allowed, one minor": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "1.0.0"
	expect: components: lws: properties: chart: version: "v1.1.0"
}

"a patch upgrade is allowed": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "1.0.0"
	parameter: version: "1.0.1"
	expect: components: lws: properties: chart: version: "v1.0.1"
}

"going back a minor is refused": test.#AddonRender & {
	@pending("vela def test records no installed version, so upgrades rules keyed on a parameter never apply")
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "1.1.0"
	parameter: version: "1.0.0"
	expect: error: =~"back"
}

"going back a patch is refused": test.#AddonRender & {
	@pending("vela def test records no installed version, so upgrades rules keyed on a parameter never apply")
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "1.1.1"
	parameter: version: "1.1.0"
	expect: error: =~"back"
}

"a skipped minor is refused": test.#AddonRender & {
	@pending("vela def test records no installed version, so upgrades rules keyed on a parameter never apply")
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: version: "0.11.1"
	parameter: version: "1.1.0"
	expect: error: =~"skip|major"
}
