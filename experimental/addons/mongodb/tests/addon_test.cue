import "vela/test"

"installs MongoDB's operator watching every namespace, for MongoDBCommunity alone": test.#AddonRender & {
	addon: ".."
	expect: components: mongodb: {
		type: "helmchart"
		properties: {
			chart: {source: "oci://quay.io/mongodb/helm-charts/mongodb-kubernetes", version: "1.7.0"}
			release: {name: "mongodb", namespace: "mongodb"}
			values: operator: {watchNamespace: "*", watchedResources: ["mongodbcommunity"]}
		}
	}
}
