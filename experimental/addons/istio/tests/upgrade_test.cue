import "vela/test"

// The check step ahead of the deploy, with what this render asks it to check.
_check: {
	_props: {...}
	out: {
		name: "istio-check"
		type: "istio-check"
		properties: {
			policies: ["deploy-istio"]
			namespace:        *"istio-system" | string
			removedRevisions: *[] | [...string]
			canaryRemoved:    *false | bool
			toSidecar:        *false | bool
			from1x:           *false | bool
		} & _props
	}
}

_health: {
	_rev: string
	out: [{resource: {kind: "Deployment", name: "istiod-\(_rev)"}, condition: type: "Available"}]
}

// A revision tag's webhook configuration and Service, pointing at a revision (addon_test.cue checks them whole).
_tag: {
	_tag: string
	_rev: string
	out: [{
		kind: "MutatingWebhookConfiguration"
		metadata: {name: "istio-revision-tag-\(_tag)", labels: {"istio.io/tag": _tag, "istio.io/rev": _rev}}
		webhooks: [...{clientConfig: service: name: "istiod-\(_rev)"}]
	}, {
		kind: "Service"
		metadata: {name: "istiod-revision-tag-\(_tag)", labels: "istio.io/rev": _rev}
		spec: selector: "istio.io/rev": _rev
	}]
}

// Upgrades read the previous parameters: a minor moves through a canary revision and a swap, never in place.

_upgrade: {
	addon:           ".."
	previousVersion: "2.0.0"
}

"a patch within the minor upgrades its revision in place": test.#AddonRender & _upgrade & {
	previousParameters: version: "1.32.0"
	parameter: version:          "1.32.1"
	expect: {
		components: {
			"istiod-1-32": properties: chart: version: "1.32.1"
			"istio-base": properties: chart: version:  "1.32.1"
		}
		application: spec: {
			components: [{name: "istio-base"}, {name: "istiod-1-32"}, {name: "istio-cni"}, {name: "ztunnel"}, {name: "istio-revision-tags"}, {name: "crate-istio"}] @exact()
			workflow: steps: [(_check & {_props: {}}).out, ...]
		}
	}
}

"a canary adds a second istiod at its minor, tagged canary, with base at the newer of the two": test.#AddonRender & _upgrade & {
	previousParameters: version: "1.31.5"
	parameter: {version: "1.31.5", canaryVersion: "1.32.1"}
	expect: {
		components: {
			"istio-base": properties: {chart: version: "1.32.1", values: defaultRevision: "1-31"}
			"istiod-1-31": {dependsOn: ["istio-base"], properties: {chart: version: "1.31.5", values: revision: "1-31"}}
			"istiod-1-32": {dependsOn: ["istio-base"], properties: {chart: version: "1.32.1", values: revision: "1-32", healthStatus: (_health & {_rev: "1-32"}).out}}
			// The node agents stay with version's revision until the swap.
			"istio-cni": {dependsOn: ["istiod-1-31"], properties: {chart: version: "1.31.5", values: revision: "1-31"}}
			ztunnel: properties: {chart: version: "1.31.5", values: revision: "1-31"}
			"istio-revision-tags": properties: objects: [for o in (_tag & {_tag: "default", _rev: "1-31"}).out {o}, for o in (_tag & {_tag: "canary", _rev: "1-32"}).out {o}]
		}
		application: spec: {
			components: [{name: "istio-base"}, {name: "istiod-1-31"}, {name: "istiod-1-32"}, {name: "istio-cni"}, {name: "ztunnel"}, {name: "istio-revision-tags"}, {name: "crate-istio"}] @exact()
			policies: [{rules: [{selector: componentNames: ["istio-base", "istiod-1-31", "istiod-1-32", "istio-cni", "ztunnel"]}]}, ...]
		}
	}
}

"the swap moves the default tag, the node agents and base to the new minor, and keeps the old as the canary": test.#AddonRender & _upgrade & {
	previousParameters: {version: "1.31.5", canaryVersion: "1.32.1"}
	parameter: {version: "1.32.1", canaryVersion: "1.31.5"}
	expect: {
		components: {
			"istio-base": properties: {chart: version: "1.32.1", values: defaultRevision: "1-32"}
			"istiod-1-32": properties: chart: version: "1.32.1"
			"istiod-1-31": properties: chart: version: "1.31.5"
			"istio-cni": {dependsOn: ["istiod-1-32"], properties: {chart: version: "1.32.1", values: revision: "1-32"}}
			ztunnel: properties: {chart: version: "1.32.1", values: revision: "1-32"}
			"istio-revision-tags": properties: objects: [for o in (_tag & {_tag: "default", _rev: "1-32"}).out {o}, for o in (_tag & {_tag: "canary", _rev: "1-31"}).out {o}]
		}
		application: spec: {
			components: [{name: "istio-base"}, {name: "istiod-1-32"}, {name: "istiod-1-31"}, {name: "istio-cni"}, {name: "ztunnel"}, {name: "istio-revision-tags"}, {name: "crate-istio"}] @exact()
			// Both revisions stay, so nothing is checked for removal.
			workflow: steps: [(_check & {_props: {}}).out, ...]
		}
	}
}

"swapping back rolls the minor back the same way": test.#AddonRender & _upgrade & {
	previousParameters: {version: "1.32.1", canaryVersion: "1.31.5"}
	parameter: {version: "1.31.5", canaryVersion: "1.32.1"}
	expect: components: {
		"istio-base": properties: values: defaultRevision: "1-31"
		ztunnel: properties: values: revision:             "1-31"
	}
}

"clearing the canary uninstalls its revision, once the check finds nothing on it": test.#AddonRender & _upgrade & {
	previousParameters: {version: "1.32.1", canaryVersion: "1.31.5"}
	parameter: version: "1.32.1"
	expect: {
		components: "istiod-1-31"?: _|_
		application: spec: {
			components: [{name: "istio-base"}, {name: "istiod-1-32"}, {name: "istio-cni"}, {name: "ztunnel"}, {name: "istio-revision-tags"}, {name: "crate-istio"}] @exact()
			workflow: steps: [(_check & {_props: {removedRevisions: ["1-31"], canaryRemoved: true}}).out, ...]
		}
	}
}

"a canary moved to another minor removes the old canary's revision": test.#AddonRender & _upgrade & {
	previousParameters: {version: "1.32.1", canaryVersion: "1.31.5"}
	parameter: {version: "1.31.5", canaryVersion: "1.32.1"}
	expect: application: spec: workflow: steps: [(_check & {_props: {}}).out, ...]
}

"a canary patched within its minor stays in place": test.#AddonRender & _upgrade & {
	previousParameters: {version: "1.31.5", canaryVersion: "1.32.0"}
	parameter: {version: "1.31.5", canaryVersion: "1.32.1"}
	expect: {
		components: "istiod-1-32": properties: chart: version: "1.32.1"
		application: spec: workflow: steps: [(_check & {_props: {}}).out, ...]
	}
}

"a new minor without a canary is refused, naming the canary route": test.#AddonRender & _upgrade & {
	previousParameters: version: "1.31.5"
	parameter: version:          "1.32.1"
	expect: error: =~#"Istio 1\.31 moves to 1\.32 through a canary, never in place: set canaryVersion=1\.32\.1 and keep version=1\.31\.5, move workloads to revision canary, then swap the two"#
}

"a stored version left at the default counts as the default it had": test.#AddonRender & _upgrade & {
	previousParameters: replicas: 1
	parameter: {version: "1.31.5", replicas: 2}
	expect: error: =~#"Istio 1\.32 moves to 1\.31 through a canary"#
}

"a canary in version's own minor is refused, since a patch moves in place": test.#AddonRender & {
	addon: ".."
	parameter: canaryVersion: "1.32.0"
	expect: error: =~#"canaryVersion 1\.32\.0 is the same minor as version 1\.32\.1: a patch upgrades in place, so set version to it instead"#
}

"a canary below 1.31.0 is refused": test.#AddonRender & {
	addon: ".."
	parameter: canaryVersion: "1.30.9"
	expect: error: =~#"canaryVersion 1\.30\.9 is older than 1\.31\.0, the oldest this addon supports"#
}

"a canary newer than the addon knows is refused": test.#AddonRender & {
	addon: ".."
	parameter: canaryVersion: "1.33.0"
	expect: error: =~#"Istio 1\.33 is newer than this addon knows"#
}

"canaryVersion is refused with a version range, which has no one minor to swap with": test.#AddonRender & {
	addon: ".."
	parameter: {version: "~1.31.0", canaryVersion: "1.32.1"}
	expect: error: =~#"canaryVersion needs an exact version, and version ~1\.31\.0 is a range"#
}

"a new namespace after install is refused": test.#AddonRender & _upgrade & {
	previousParameters: namespace: "istio-system"
	parameter: namespace:          "mesh"
	expect: error: =~#"Istio runs in istio-system: namespace can't change once installed. Disable the addon and enable it again to move it"#
}

"a switch to sidecar mode has the check look for anything still in ambient": test.#AddonRender & _upgrade & {
	previousParameters: {}
	parameter: dataPlane: "sidecar"
	expect: application: spec: workflow: steps: [(_check & {_props: toSidecar: true}).out, ...]
}

"an upgrade from 1.0.2 keeps its istio-system namespace and has the check refuse while 1.0.2's Istio is there": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.2"
	expect: application: spec: {
		policies: [_, _, _, _, {
			type: "garbage-collect"
			name: "istio-keep-1x"
			properties: {rules: [{selector: {componentNames: ["ns-istio-system"]} @exact(), propagation: "orphan"}] @exact()} @exact()
		}] @exact()
		workflow: steps: [{name: "install-owners"}, (_check & {_props: from1x: true}).out, ...]
	}
}

"no keep rule for 1.0.2's namespace on a 2.x upgrade": test.#AddonRender & _upgrade & {
	previousParameters: replicas: 2
	expect: application: spec: policies: [_, _, _, _] @exact()
}
