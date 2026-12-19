import "vela/test"

"placeholder renders": test.#AddonRender & {
	addon: ".."
	expect: application: kind: "Application"
}
