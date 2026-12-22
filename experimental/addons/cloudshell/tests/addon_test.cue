import "vela/test"

_a: addon: ".."

// --- the install ---

"installs cloudtty's chart 0.5.0 in vela-system, under the 0.0.x addon's names, after the CRD": test.#AddonRender & _a & {
	expect: {
		components: "cloudshell-operator": {
			type: "helmchart"
			dependsOn: [=~"^cloudshell-operator-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "cloudtty", repoURL: "https://cloudtty.github.io/cloudtty", version: "0.5.0"} @exact()
				release: {name: "cloudshell-operator", namespace: "vela-system"}
				options: includeCRDs: false
				values: {
					fullnameOverride: "cloudshell-operator-cloudtty"
					installCRDs:      false
					image: tag: "v0.5.0"
					jobTemplate: image: {registry: "", repository: "oamdev/cloudshell", tag: "v1.12.0"} @exact()
					global?:       _|_
					resources?:    _|_
					nodeSelector?: _|_
					tolerations?:  _|_
				}
			}
		}
		application: spec: workflow: steps: [{name: "install-owners"}, {name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}] @exact()
	}
}

"runs on the hub alone, where VelaUX makes its CloudShells": test.#AddonRender & _a & {
	expect: application: spec: policies: [{type: "topology", name: "deploy-cloudshell", properties: clusters: ["local"] @exact()}] @contains()
}

"the deploy step applies the CRD and the chart only": test.#AddonRender & _a & {
	expect: application: spec: {
		policies: [{type: "override", name: "cloudshell-deploy", properties: selector: ["cloudshell-operator", "cloudshell-operator-crds-access", =~"^cloudshell-operator-crds-[0-9a-f]{10}$"] @exact()}] @contains()
		workflow: steps: [_, _, _, {name: "deploy", type: "deploy", properties: policies: ["deploy-cloudshell", "cloudshell-deploy"] @exact()}, _, _]
	}
}

"needs neither Flux nor Argo CD on the vela installer": test.#AddonRender & _a & {
	expect: plan: dependencies: [{name: "fluxcd" | "argocd"}] @contains() @not()
}

// --- the CRD ---

"applies the CloudShell CRD from the chart's tag in a Job": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^cloudshell-operator-crds-[0-9a-f]{10}$"
		type: "task"
		properties: env: [{name: "HOME"}, {name: "CRDS", value: "https://raw.githubusercontent.com/cloudtty/cloudtty/v0.5.0/charts/cloudtty/_crds/cloudshell.cloudtty.io_cloudshells.yaml"}, {name: "FIELD_MANAGER", value: "cloudshell-operator-addon"}] @exact()
	}] @contains()
}

"takes the CRD from the 0.0.x install, whose Helm release and Application would each delete it on the upgrade": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^cloudshell-operator-crds-[0-9a-f]{10}$"
		properties: cmd: ["sh", "-c", =~"kubectl annotate customresourcedefinition cloudshells\\.cloudshell\\.cloudtty\\.io helm\\.sh/resource-policy=keep --overwrite" & =~"kubectl label customresourcedefinition cloudshells\\.cloudshell\\.cloudtty\\.io app\\.oam\\.dev/name- app\\.oam\\.dev/namespace- owner\\.oam\\.dev/kind- owner\\.oam\\.dev/name- owner\\.oam\\.dev/namespace-"]
	}] @contains()
}

"crdsURL moves the CRD's download to a mirror": test.#AddonRender & _a & {
	parameter: crdsURL: "https://mirror.example.com/cloudtty/"
	expect: application: spec: components: [{
		name: =~"^cloudshell-operator-crds-"
		properties: env: [_, {value: "https://mirror.example.com/cloudtty/v0.5.0/charts/cloudtty/_crds/cloudshell.cloudtty.io_cloudshells.yaml"}, _]
	}] @contains()
}

"refuses a CRDs URL that isn't one": test.#AddonRender & _a & {
	parameter: crdsURL: "mirror.example.com"
	expect: error: =~"mirror\\.example\\.com"
}

"keeps the CRD, and every user's CloudShell, when disabled": test.#AddonRender & _a & {
	expect: application: spec: policies: [{type: "garbage-collect", name: "cloudshell-operator-keep-crds", properties: rules: [{
		selector: {componentNames: ["cloudshell-operator"], resourceTypes: ["CustomResourceDefinition"]}
		strategy: "never"
	}]}] @contains()
}

// --- the terminal ---

"terminalImage picks the terminal, split as the chart takes it": test.#AddonRender & _a & {
	parameter: terminalImage: "registry.example.com:5000/team/shell:2026.12"
	expect: components: "cloudshell-operator": properties: values: jobTemplate: image: {registry: "", repository: "registry.example.com:5000/team/shell", tag: "2026.12"}
}

"refuses a terminal image with no tag": test.#AddonRender & _a & {
	parameter: terminalImage: "oamdev/cloudshell"
	expect: error: =~"oamdev/cloudshell"
}

"refuses a terminal image by digest, which the chart can't write": test.#AddonRender & _a & {
	parameter: terminalImage: "oamdev/cloudshell@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	expect: error: =~"sha256"
}

// --- pods ---

"imageRegistry prefixes both images, the terminal's own host given way": test.#AddonRender & _a & {
	parameter: {imageRegistry: "mirror.example.com/", terminalImage: "docker.io/oamdev/cloudshell:v1.12.0"}
	expect: components: "cloudshell-operator": properties: values: {
		global: imageRegistry: "mirror.example.com"
		jobTemplate: image: {repository: "oamdev/cloudshell", tag: "v1.12.0"}
	}
}

"imageRegistry keeps a terminal image's path that names no host": test.#AddonRender & _a & {
	parameter: imageRegistry: "mirror.example.com"
	expect: components: "cloudshell-operator": properties: values: jobTemplate: image: repository: "oamdev/cloudshell"
}

"pull secrets go to the operator and the terminals": test.#AddonRender & _a & {
	parameter: imagePullSecrets: ["mirror"]
	expect: components: "cloudshell-operator": properties: values: global: imagePullSecrets: ["mirror"] @exact()
}

"resources and placement reach the operator's pod": test.#AddonRender & _a & {
	parameter: {
		resources: {requests: {cpu: "10m", memory: "64Mi"}, limits: memory: "128Mi"}
		nodeSelector: role: "platform"
		tolerations: [{key: "platform", operator: "Exists", effect: "NoSchedule"}]
	}
	expect: components: "cloudshell-operator": properties: values: {
		resources: {requests: {cpu: "10m", memory: "64Mi"}, limits: memory: "128Mi"}
		nodeSelector: role: "platform"
		tolerations: [{key: "platform", operator: "Exists", effect: "NoSchedule"}]
	}
}

"refuses a CPU amount that isn't one": test.#AddonRender & _a & {
	parameter: resources: limits: cpu: "lots"
	expect: error: =~"lots"
}

// --- versions ---

"refuses a chart before 0.5.0, whose job template its operator can't fill": test.#AddonRender & _a & {
	parameter: version: "0.4.0"
	expect: error: =~"0\\.4\\.0"
}

"refuses cloudtty 0.6 and later, which drop the field VelaUX writes": test.#AddonRender & _a & {
	parameter: version: "0.8.10"
	expect: error: =~"cloudtty 0\\.8\\.10 drops the CloudShell's configmapName, which VelaUX writes each user's kubeconfig through"
}

"refuses a range, since the CRD comes from one release": test.#AddonRender & _a & {
	parameter: version: "~0.5.0"
	expect: error: _
}

"a later 0.5 patch moves the chart, its operator and the CRD together": test.#AddonRender & _a & {
	parameter: version: "0.5.1"
	expect: {
		components: "cloudshell-operator": properties: {chart: version: "0.5.1", values: image: tag: "v0.5.1"}
		application: spec: components: [{name: =~"^cloudshell-operator-crds-", properties: env: [_, {value: =~"/v0\\.5\\.1/"}, _]}] @contains()
	}
}

// --- the shared install ---

"values win over a parameter": test.#AddonRender & _a & {
	parameter: values: {jobTemplate: image: tag: "v1.12.1", featureGates: AllowSecretStoreKubeconfig: true}
	expect: components: "cloudshell-operator": properties: values: {jobTemplate: image: tag: "v1.12.1", featureGates: AllowSecretStoreKubeconfig: true}
}

"chartInstall false installs nothing": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: {
		components: "cloudshell-operator"?: _|_
		application: spec: components: [] @exact()
	}
}

"installs with Flux, keeping no 0.0.x record": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: {
		plan: scenarios: flux: true
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		components: "cloudshell-operator": {
			type: "k8s-objects"
			dependsOn: [=~"^cloudshell-operator-crds-"] @exact()
			properties: objects: [{kind: "HelmRelease", spec: {chart: spec: version: "0.5.0", values: {installCRDs: false, fullnameOverride: "cloudshell-operator-cloudtty"}}}] @contains()
		}
	}
}

"installs with Argo CD": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: {
		plan: scenarios: argo: true
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		components: "cloudshell-operator": properties: objects: [{kind: "Application", spec: source: {chart: "cloudtty", targetRevision: "0.5.0"}}] @contains()
	}
}

"a chart mirror moves the repository": test.#AddonRender & _a & {
	parameter: chart: repoURL: "https://charts.example.com/mirror"
	expect: components: "cloudshell-operator": properties: chart: repoURL: "https://charts.example.com/mirror"
}
