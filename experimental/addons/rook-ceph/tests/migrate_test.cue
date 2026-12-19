import ( "vela/test"

	// No earlier version of the addon exists, so no migrations: a guard ahead of the deploy and a check after it, both on
	// every install.
)

"ships the two checks and nothing that changes the cluster": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "rook-ceph-migrations": properties: objects: [{
			kind: "ConfigMap"
			metadata: {name: "rook-ceph-migrations", namespace: "vela-system", labels: "addons.oam.dev/migrations-for": "rook-ceph"}
			data: {
				"existing-install": =~"phase: guard"
				"csi-ready":        =~"phase: verify"
			} @exact()
		}]
		application: spec: {
			components: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"the guard may only list Deployments": test.#AddonRender & {
	addon: ".."
	expect: components: "rook-ceph-guard-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "rook-ceph-guard"
			rules: [{apiGroups: ["apps"], resources: ["deployments"], verbs: ["list"]}] @exact()
		}] @contains()
	}
}

"the check may get each driver, its controller and its node plugin, by name, and nothing else": test.#AddonRender & {
	addon: ".."
	expect: components: "rook-ceph-verify-access": properties: {
		objects: [{
			kind: "ClusterRole"
			metadata: name: "rook-ceph-verify"
			rules: [
				{apiGroups: ["csi.ceph.io"], resources: ["drivers"], resourceNames: ["rook-ceph.rbd.csi.ceph.com", "rook-ceph.cephfs.csi.ceph.com"], verbs: ["get"]},
				{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["rook-ceph.rbd.csi.ceph.com-ctrlplugin", "rook-ceph.cephfs.csi.ceph.com-ctrlplugin"], verbs: ["get"]},
				{apiGroups: ["apps"], resources: ["daemonsets"], resourceNames: ["rook-ceph.rbd.csi.ceph.com-nodeplugin", "rook-ceph.cephfs.csi.ceph.com-nodeplugin"], verbs: ["get"]},
			] @exact()
		}] @contains()
	}
}

"the check reads only the drivers turned on": test.#AddonRender & {
	addon: ".."
	parameter: drivers: {rbd: false, nfs: true}
	expect: application: spec: {
		components: [{
			name: =~"^verify-[0-9a-f]{10}$"
			properties: {
				cmd: ["/migrate", "-addon", "rook-ceph", "-phase", "verify", "-context", =~#""drivers":\["rook-ceph.cephfs.csi.ceph.com","rook-ceph.nfs.csi.ceph.com"\]"#] @exact()
			}
		}] @contains()
	}
}

"the guard knows the operator's namespace": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		components: [{
			name: =~"^guard-[0-9a-f]{10}$"
			type: "task"
			properties: {
				cmd: ["/migrate", "-addon", "rook-ceph", "-phase", "guard", "-context", =~#""operatorNamespace":"rook-ceph""#] @exact()
			}
		}] @contains()
	}
}

"no checks with chartInstall false": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: application: spec: {
		components: [{name: =~"^(guard|verify)-"}] @contains() @not()
	}
}
