import "vela/test"

"installs MongoDB's operator watching every namespace, for MongoDBCommunity alone": test.#AddonRender & {
	addon: ".."
	expect: components: mongodb: {
		type: "helmchart"
		properties: {
			chart: {source: "oci://quay.io/mongodb/helm-charts/mongodb-kubernetes", version: "1.17.0"}
			release: {name: "mongodb", namespace: "mongodb"}
			values: operator: {watchNamespace: "*", watchedResources: ["mongodbcommunity"]}
		}
	}
}

"chartInstall false installs the replica-set component alone, for an operator already running": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: components: {"crate-mongodb": _} @exact()
}
