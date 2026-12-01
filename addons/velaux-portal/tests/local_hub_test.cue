import "vela/test"

"keeps a join token for a hub on this cluster, served over https": test.#AddonRender & {
	addon: ".."
	parameter: localHub: true
	expect: components: "velaux-portal-server": properties: {
		cmd: ["--tls-secret=velaux-portal-server-tls", "--local-hub=local", "--local-hub-token-secret=velaux-local-hub-join"] @contains()
		ports: [{port: 8000, protocol: "TCP", expose: true}, {port: 8443, protocol: "TCP", expose: true}]
	}
}

"names the local hub as asked": test.#AddonRender & {
	addon: ".."
	parameter: {localHub: true, localHubName: "this-cluster"}
	expect: components: "velaux-portal-server": properties: cmd: ["--local-hub=this-cluster"] @contains()
}
