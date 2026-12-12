import "vela/test"

// The crate's install: an Application holding the v1alpha1 line's definitions, which Applications name as
// terraform/v1alpha1/<name>.
_crateDefs: properties: objects: [{
	kind: "Application"
	metadata: name: "crate-terraform"
	spec: components: [{
		properties: {
			objects: [
				for n in ["configuration", "provider"] {
					kind: "ComponentDefinition"
					metadata: name: "terraform-v1alpha1-\(n)"
					spec: {crate: "terraform", apiVersion: "v1alpha1"}
				},
			] @contains()
		}
	}]
}]

_raw: "https://raw.githubusercontent.com/kubevela/terraform-controller"

// The runner images, by digest.
_tf11: "oamdev/docker-terraform:1.1.6@sha256:92a21948dfb27dd2e842077adcc769dd85bcf8b1e0785eb0abcf24895858b881"
_tf15: "oamdev/docker-terraform:1.2.1@sha256:8054ece3519c4752767583b3d6c4395afeb19d35a96ecc849104cf4aaff67065"
_tofu: "oamdev/docker-terraform:1.3.0-alpha.1@sha256:e91120e1277061f441a74f09516fcbfe674c2a2a1626c2112166a09473aaba81"

// The Job applying the controller's two CRDs, before the chart, on every install and upgrade to a new version.
_crdsJob: {
	name: =~"^terraform-controller-crds-[0-9a-f]{10}$"
	type: "task"
	dependsOn: ["terraform-controller-crds-access"]
	properties: {
		image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
		restart: "OnFailure"
		env: [{name: "HOME", value: "/tmp"}, {name: "CRDS", value: string}, {name: "FIELD_MANAGER", value: "terraform-controller-addon"}] @exact()
	}
	traits: [{type: "service-account", properties: name: "terraform-controller-crds"}, {type: "json-patch"}]
}

_crds: {
	_base: *_raw | string
	_v:    *"0.9.1" | string
	out:   "\(_base)/v\(_v)/chart/crds/terraform.core.oam.dev_configurations.yaml \(_base)/v\(_v)/chart/crds/terraform.core.oam.dev_providers.yaml"
}

"installs terraform-controller 0.9.1 as release terraform-controller in vela-system, on the hub, CRDs from a Job": test.#AddonRender & {
	addon: ".."
	expect: {
		components: "terraform-controller": {
			type: "helmchart"
			dependsOn: [=~"^terraform-controller-crds-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "terraform-controller", repoURL: "https://kubevela.github.io/charts", version: "0.9.1"}
				release: {name: "terraform-controller", namespace: "vela-system"}
				options: includeCRDs: false
				values: {
					image: {pullPolicy: "IfNotPresent", repository?: _|_}
					terraformImage: _tf11
					backend: namespace: "vela-system"
					featureGates: AllowDeleteProvisioningResource: true
					controllerNamespace?: _|_
					jobNodeSelector?:     _|_
					jobBackoffLimit?:     _|_
					resources?:           _|_
					gitImage?:            _|_
					busyboxImage?:        _|_
				} @exact()
			}
		}
		components: "crate-terraform": _crateDefs
		application: spec: {
			components: [_crdsJob & {properties: env: [_, {value: (_crds & {}).out}, _]}] @contains()
			policies: [
				{type: "topology", name: "deploy-terraform", properties: {clusters: ["local"]} @exact()},
				{name: "terraform-controller-crds-clean-up", type: "garbage-collect", properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]},
			] @contains()
		}
	}
}

"the CRDs Job's account may touch CustomResourceDefinitions only": test.#AddonRender & {
	addon: ".."
	expect: components: "terraform-controller-crds-access": properties: objects: [{
		kind: "ServiceAccount"
		metadata: {name: "terraform-controller-crds", namespace: "vela-system"}
	}, {
		kind: "ClusterRole"
		rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}] @exact()
	}, {
		kind: "ClusterRoleBinding"
		subjects: [{kind: "ServiceAccount", name: "terraform-controller-crds", namespace: "vela-system"}]
	}] @exact()
}

"names both CRDs for the owners check": test.#AddonRender & {
	addon: ".."
	expect: application: spec: workflow: steps: [{
		name: "install-owners"
		properties: crdNames: ["configurations.terraform.core.oam.dev", "providers.terraform.core.oam.dev"]
	}] @contains()
}

"crdsURL points the Job at a mirror of the repository": test.#AddonRender & {
	addon: ".."
	parameter: crdsURL: "https://mirror.example.com/terraform-controller/"
	expect: application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_base: "https://mirror.example.com/terraform-controller"}).out}, _]}] @contains()
}

"an older chart in 0.9 applies its own release's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.9.0"
	expect: {
		components: "terraform-controller": properties: chart: version: "0.9.0"
		application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {_v: "0.9.0"}).out}, _]}] @contains()
	}
}

"refuses a chart older than 0.9.0, whose Configuration has no gitRef": test.#AddonRender & {
	addon: ".."
	parameter: version: "0.8.2"
	expect: error:      =~"version 0\\.8\\.2 is older than 0\\.9\\.0"
}

"refuses a range, since the CRDs come from one release": test.#AddonRender & {
	addon: ".."
	parameter: version: "~0.9.1"
	expect: error:      =~"version ~0\\.9\\.1 is a range, and the CRDs Job applies one release's CRDs: give an exact version"
}

"runner terraform-1.5 runs Terraform 1.5": test.#AddonRender & {
	addon: ".."
	parameter: runner: "terraform-1.5"
	expect: components: "terraform-controller": properties: values: terraformImage: _tf15
}

"runner opentofu runs OpenTofu": test.#AddonRender & {
	addon: ".."
	parameter: runner: "opentofu"
	expect: components: "terraform-controller": properties: values: terraformImage: _tofu
}

"refuses a runner the addon doesn't know": test.#AddonRender & {
	addon: ".."
	parameter: runner: "terraform-1.9"
	expect: error:     =~"terraform-1\\.9"
}

"runnerImage wins over runner": test.#AddonRender & {
	addon: ".."
	parameter: {runner: "opentofu", runnerImage: "registry.example.com/runners/tofu:1.13"}
	expect: components: "terraform-controller": properties: values: terraformImage: "registry.example.com/runners/tofu:1.13"
}

"jobNamespace runs every Job in one namespace": test.#AddonRender & {
	addon: ".."
	parameter: jobNamespace: "vela-system"
	expect: components: "terraform-controller": properties: values: controllerNamespace: "vela-system"
}

"refuses a jobNamespace that is not a namespace name": test.#AddonRender & {
	addon: ".."
	parameter: jobNamespace: "Vela_System"
	expect: error:           =~"Vela_System"
}

"jobNodeSelector reaches the Jobs as the JSON string every chart reads": test.#AddonRender & {
	addon: ".."
	parameter: jobNodeSelector: {"kubernetes.io/arch": "amd64", pool: "terraform"}
	expect: components: "terraform-controller": properties: values: jobNodeSelector: #"{"kubernetes.io/arch":"amd64","pool":"terraform"}"#
}

// The chart writes each into an env value unquoted, so each is quoted for YAML to read it as text.
"jobResources size the Jobs, quoted so a plain number stays text": test.#AddonRender & {
	addon: ".."
	parameter: jobResources: {requests: {cpu: 1, memory: "1Gi"}, limits: cpu: "1500m"}
	expect: components: "terraform-controller": properties: values: resources: {
		requests: {cpu: "'1'", memory: "'1Gi'"} @exact()
		limits: {cpu: "'1500m'"} @exact()
	} @exact()
}

"refuses a jobResources memory Kubernetes can't read": test.#AddonRender & {
	addon: ".."
	parameter: jobResources: limits: memory: "lots"
	expect: error: =~"lots"
}

"jobBackoffLimit reaches the controller as text": test.#AddonRender & {
	addon: ".."
	parameter: jobBackoffLimit: 3
	expect: components: "terraform-controller": properties: values: jobBackoffLimit: "'3'"
}

"refuses a negative jobBackoffLimit": test.#AddonRender & {
	addon: ".."
	parameter: jobBackoffLimit: -1
	expect: error:              =~"jobBackoffLimit"
}

"imageRegistry reaches the controller, git, busybox and runner images, digests kept": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/mirror/", runner: "opentofu"}
	expect: components: "terraform-controller": properties: values: {
		image: repository: "registry.example.com/mirror/oamdev/terraform-controller"
		gitImage:       "registry.example.com/mirror/alpine/git:2.54.0@sha256:6a1fdb962814ca11508ca8d1bab94375b5b7ac4e4a9a40981c29fc32c02f095d"
		busyboxImage:   "registry.example.com/mirror/busybox:1.38.0@sha256:a46257e06c82ad85242d0d38077d0a52d9896389ca60a1a59d3463db586e5fa4"
		terraformImage: "registry.example.com/mirror/\(_tofu)"
	}
}

"imageRegistry leaves your own runnerImage alone": test.#AddonRender & {
	addon: ".."
	parameter: {imageRegistry: "registry.example.com/mirror", runnerImage: "other.example.com/tf:1"}
	expect: components: "terraform-controller": properties: values: terraformImage: "other.example.com/tf:1"
}

"values win over runner and the rest": test.#AddonRender & {
	addon: ".."
	parameter: {runner: "opentofu", values: {terraformImage: "oamdev/docker-terraform:1.1.5", githubBlocked: "'true'"}}
	expect: components: "terraform-controller": properties: values: {
		terraformImage: "oamdev/docker-terraform:1.1.5"
		githubBlocked:  "'true'"
		backend: namespace: "vela-system"
	}
}

"upgradeCRD true renders the same as false: the CRDs Job applies the CRDs either way": test.#AddonRender & {
	addon: ".."
	parameter: upgradeCRD: true
	expect: {
		components: "terraform-controller": properties: {
			options: includeCRDs: false
			values: {terraformImage: _tf11, upgradeCRD?: _|_}
		}
		application: spec: components: [_crdsJob & {properties: env: [_, {value: (_crds & {}).out}, _]}] @contains()
	}
}

"clusters names where the controller goes": test.#AddonRender & {
	addon: ".."
	parameter: clusters: ["local", "prod-east"]
	expect: application: spec: policies: [{type: "topology", name: "deploy-terraform", properties: clusters: ["local", "prod-east"]}] @contains()
}

"releaseName takes over a release of another name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "tf-controller"
	expect: components: "terraform-controller": properties: release: name: "tf-controller"
}

"runner may move forward from Terraform 1.1 to 1.5": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: runner: "terraform-1.1"
	parameter: runner:          "terraform-1.5"
	expect: components: "terraform-controller": properties: values: terraformImage: _tf15
}

"runner may move forward from Terraform to OpenTofu": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: runner: "terraform-1.5"
	parameter: runner:          "opentofu"
	expect: components: "terraform-controller": properties: values: terraformImage: _tofu
}

"refuses moving runner back from OpenTofu to Terraform 1.5": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: runner: "opentofu"
	parameter: runner:          "terraform-1.5"
	expect: error:              =~"runner can't go back from opentofu to terraform-1\\.5"
}

"refuses moving runner back from OpenTofu to the default, Terraform 1.1": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: runner: "opentofu"
	expect: error: =~"runner can't go back from opentofu to terraform-1\\.1"
}

"refuses moving runner back from Terraform 1.5 to 1.1": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: runner: "terraform-1.5"
	parameter: runner:          "terraform-1.1"
	expect: error:              =~"runner can't go back from terraform-1\\.5 to terraform-1\\.1"
}

"runnerImage is the deliberate way back past the refusal": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: runner: "opentofu"
	parameter: {runner: "terraform-1.5", runnerImage: _tf15}
	expect: components: "terraform-controller": properties: values: terraformImage: _tf15
}

"keeping the same runner is fine": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: runner: "opentofu"
	parameter: runner:          "opentofu"
	expect: components: "terraform-controller": properties: values: terraformImage: _tofu
}

"flux: a HelmRelease in vela-system that skips the CRDs, after the Job, needing fluxcd 4": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: {
		components: "terraform-controller": {
			type: "k8s-objects"
			dependsOn: [=~"^terraform-controller-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "HelmRepository"
				spec: url: "https://kubevela.github.io/charts"
			}, {
				kind: "HelmRelease"
				metadata: {name: "terraform-controller", namespace: "vela-system"}
				spec: {
					releaseName:      "terraform-controller"
					targetNamespace:  "vela-system"
					storageNamespace: "vela-system"
					chart: spec: {chart: "terraform-controller", version: "0.9.1"}
					install: crds: "Skip"
					upgrade: crds: "Skip"
					values: terraformImage: _tf11
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
	}
}

"argo: an Argo CD Application that skips the CRDs, after the Job, needing argocd 1": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: {
		components: "terraform-controller": {
			dependsOn: [=~"^terraform-controller-crds-[0-9a-f]{10}$"] @exact()
			properties: objects: [{
				kind: "Application"
				metadata: name: "terraform-controller"
				spec: {
					source: {repoURL: "https://kubevela.github.io/charts", chart: "terraform-controller", targetRevision: "0.9.1", helm: {skipCrds: true, releaseName: "terraform-controller", values: =~"terraformImage: oamdev/docker-terraform:1\\.1\\.6@"}}
					destination: namespace: "vela-system"
				}
			}] @exact()
		}
		application: spec: components: [_crdsJob] @contains()
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
	}
}

"chartInstall false ships the crate and the Config templates alone": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: {
		components: "crate-terraform": _crateDefs
		components: "terraform-controller-crds-access"?: _|_
		components: "terraform-controller"?:  _|_
		application: spec: {
			components: [{type: "helmchart" | "task"}] @contains() @not()
			policies: [{name: "terraform-controller-crds-clean-up"}] @contains() @not()
		}
	}
}

"refuses unsetting jobNamespace once set, which terraform-controller can't follow": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: jobNamespace: "vela-system"
	expect: error: =~"jobNamespace can't be unset once set"
}

"jobNamespace may move to another namespace": test.#AddonRender & {
	addon:           ".."
	previousVersion: "2.0.0"
	previousParameters: jobNamespace: "vela-system"
	parameter: jobNamespace:          "terraform-jobs"
	expect: components: "terraform-controller": properties: values: controllerNamespace: "terraform-jobs"
}
