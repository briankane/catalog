import "vela/test"

_a: addon: ".."

// --- the install ---

"installs VelaUX's chart 1.12.0 as a hub in vela-system, after the admin Job": test.#AddonRender & _a & {
	expect: {
		components: velaux: {
			type: "helmchart"
			dependsOn: ["velaux-admin-access", =~"^velaux-admin-[0-9a-f]{10}$", "velaux-adopt-access", =~"^velaux-adopt-[0-9a-f]{10}$"] @exact()
			properties: {
				chart: {source: "velaux", repoURL: "https://kubevela.github.io/charts", version: "1.12.0"} @exact()
				release: {name: "velaux", namespace: "vela-system"}
				values: {
					mode:                "hub"
					dbType:              "kubeapi"
					initAdminSecret:     "velaux-admin"
					enableImpersonation: true
					serviceType:         "ClusterIP"
					serviceAccountName:  "kubevela-ux"
					replicas:            1
					serviceKeyLifetime:  "2160h"
					tokenIntegrations: [] @exact()
					dbURL?:       _|_
					dbURLSecret?: _|_
					domain?:      _|_
					repo?:        _|_
					portal?:      _|_
					sso?:         _|_
					resources?:   _|_
				}
				options?: _|_
			}
		}
		application: spec: workflow: steps: [{name: "install-owners"}, {name: "guard"}, {name: "guard-clean-up"}, {name: "deploy"}, {name: "verify"}, {name: "verify-clean-up"}] @exact()
	}
}

"needs neither Flux nor Argo CD on the vela installer": test.#AddonRender & _a & {
	expect: plan: dependencies: [{name: "fluxcd" | "argocd"}] @contains() @not()
}

"runs on the hub alone": test.#AddonRender & _a & {
	expect: application: spec: policies: [{type: "topology", name: "deploy-velaux", properties: clusters: ["local"] @exact()}] @contains()
}

"the deploy step applies the admin Job, the adopt Job and the chart only": test.#AddonRender & _a & {
	expect: application: spec: {
		policies: [{type: "override", name: "velaux-deploy", properties: selector: ["velaux-admin-access", =~"^velaux-admin-[0-9a-f]{10}$", "velaux-adopt-access", =~"^velaux-adopt-[0-9a-f]{10}$", "velaux"] @exact()}] @contains()
		workflow: steps: [_, _, _, {name: "deploy", type: "deploy", properties: policies: ["deploy-velaux", "velaux-deploy"] @exact()}, _, _]
	}
}

// --- the first admin ---

"generates velaux-admin in a Job that may read it alone, and create, but never read, others": test.#AddonRender & _a & {
	expect: components: {
		"velaux-admin-access": properties: objects: [{
			kind: "ServiceAccount"
			metadata: {name: "velaux-admin", namespace: "vela-system"}
		}, {
			kind: "Role"
			metadata: {name: "velaux-admin", namespace: "vela-system"}
			rules: [
				{apiGroups: [""], resources: ["secrets"], resourceNames: ["velaux-admin"], verbs: ["get"] @exact()},
				{apiGroups: [""], resources: ["secrets"], verbs: ["create"] @exact(), resourceNames?: _|_},
			] @exact()
		}, {
			kind: "RoleBinding"
			roleRef: name: "velaux-admin"
			subjects: [{kind: "ServiceAccount", name: "velaux-admin", namespace: "vela-system"}]
		}] @exact()
	}
	expect: application: spec: components: [{
		name: =~"^velaux-admin-[0-9a-f]{10}$"
		type: "task"
		dependsOn: ["velaux-admin-access"]
		properties: {
			image: =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
			cmd: ["sh", "-c", =~"kubectl get secret \"\\$SECRET\" -n vela-system -o name"]
			env: [{name: "HOME", value: "/tmp"}, {name: "SECRET", value: "velaux-admin"}] @exact()
		}
		traits: [{type: "service-account", properties: name: "velaux-admin"}, {type: "json-patch"}] @exact()
	}] @contains()
}

"the admin Job's password meets VelaUX's rule, stays in memory, and is never printed": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^velaux-admin-"
		properties: cmd: [_, _, =~"head -c 16" & =~"\\*\\[A-Za-z\\]\\*" & =~"\\*\\[0-9\\]\\*" & =~"--from-file=password=/tmp/password" & !~"echo \"\\$p\"" & !~"--from-literal=password"]
		traits: [_, {properties: operations: [
			{path: "/spec/backoffLimit"},
			{path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534}},
			{path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}},
			{path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: medium: "Memory"}]},
			{path: "/spec/template/spec/containers/0/volumeMounts"},
		] @exact()}]
	}] @contains()
}

"the admin Job leaves a Secret that is already there alone, and its pods go with it": test.#AddonRender & _a & {
	expect: application: spec: {
		components: [{name: =~"^velaux-admin-[0-9a-f]", properties: cmd: [_, _, =~"left as it is\"\n\texit 0"]}] @contains()
		policies: [{name: "velaux-admin-clean-up", type: "garbage-collect", properties: rules: [{
			selector: {componentNames: ["velaux-admin-access", =~"^velaux-admin-[0-9a-f]{10}$"], resourceTypes: ["Job"]}
			propagation: "cascading"
		}]}] @contains()
	}
}

"a Secret of your own replaces the generated one, and no Job runs": test.#AddonRender & _a & {
	parameter: initAdminSecret: "first-admin"
	expect: {
		components: velaux: {
			dependsOn: ["velaux-adopt-access", =~"^velaux-adopt-"] @exact()
			properties: values: initAdminSecret: "first-admin"
		}
		components: "velaux-admin-access"?: _|_
		application: spec: components: [{name: =~"^velaux-admin-"}] @contains() @not()
		application: spec: policies: [{name: "velaux-admin-clean-up"}] @contains() @not()
	}
}

"the admin Secret's name is checked": test.#AddonRender & _a & {
	parameter: initAdminSecret: "First Admin"
	expect: error: =~"First Admin"
}

// --- the datastore ---

"keeps the kubeapi datastore's namespace when disabled, and takes a kept or 1.x one back": test.#AddonRender & _a & {
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "velaux-keep-store"
		properties: rules: [{selector: {componentNames: ["velaux"], resourceTypes: ["Namespace"], resourceNames: ["kubevela"]}, strategy: "never"}] @exact()
	}, {
		type: "take-over"
		name: "velaux-store-take-over"
		properties: rules: [{selector: {componentNames: ["velaux"], resourceTypes: ["Namespace"], resourceNames: ["kubevela"]}}] @exact()
	}] @contains()
}

"database names the kubeapi namespace, which the keep and take-over rules follow": test.#AddonRender & _a & {
	parameter: database: "velaux-store"
	expect: {
		components: velaux: properties: values: database: "velaux-store"
		application: spec: policies: [
			{name: "velaux-keep-store", properties: rules: [{selector: resourceNames: ["velaux-store"]}]},
			{name: "velaux-store-take-over", properties: rules: [{selector: resourceNames: ["velaux-store"]}]},
		] @contains()
	}
}

"a database reads its URL from dbURLSecret, never as a value": test.#AddonRender & _a & {
	parameter: {dbType: "mongodb", database: "velaux", dbURLSecret: name: "velaux-db"}
	expect: {
		components: velaux: properties: values: {
			dbType: "mongodb"
			dbURLSecret: {name: "velaux-db", key: "url"} @exact()
			dbURL?: _|_
		}
		application: spec: policies: [{name: "velaux-keep-store" | "velaux-store-take-over"}] @contains() @not()
	}
}

"dbURLSecret takes another key": test.#AddonRender & _a & {
	parameter: {dbType: "postgres", dbURLSecret: {name: "velaux-db", key: "connection"}}
	expect: components: velaux: properties: values: dbURLSecret: {name: "velaux-db", key: "connection"}
}

"the 1.x dbURL still works": test.#AddonRender & _a & {
	parameter: {dbType: "mongodb", dbURL: "mongodb://db:27017"}
	expect: components: velaux: properties: values: {dbURL: "mongodb://db:27017", dbURLSecret?: _|_}
}

"refuses dbURL with dbURLSecret": test.#AddonRender & _a & {
	parameter: {dbType: "mongodb", dbURL: "mongodb://db:27017", dbURLSecret: name: "velaux-db"}
	expect: error: =~"dbURL and dbURLSecret both give the database URL"
}

"refuses a database URL with kubeapi": test.#AddonRender & _a & {
	parameter: dbURLSecret: name: "velaux-db"
	expect: error: =~"dbType kubeapi keeps VelaUX's records in the cluster"
}

"refuses a database with no URL": test.#AddonRender & _a & {
	parameter: dbType: "postgres"
	expect: error: =~"dbType postgres needs dbURLSecret"
}

"refuses mysql, which VelaUX 1.12 doesn't start with": test.#AddonRender & _a & {
	parameter: {dbType: "mysql", dbURLSecret: name: "velaux-db"}
	expect: error: =~"dbType mysql: VelaUX 1.12 doesn't start with it"
}

"the URL Secret's name is checked": test.#AddonRender & _a & {
	parameter: {dbType: "mongodb", dbURLSecret: name: "Velaux DB"}
	expect: error: =~"Velaux DB"
}

// --- access ---

"impersonation is on by default, and off on request": test.#AddonRender & _a & {
	parameter: enableImpersonation: false
	expect: components: velaux: properties: values: enableImpersonation: false
}

"refuses switching impersonation off through values alone": test.#AddonRender & _a & {
	parameter: values: enableImpersonation: false
	expect: error: =~"values.enableImpersonation false binds VelaUX's ServiceAccount to cluster-admin"
}

"refuses a portal through values": test.#AddonRender & _a & {
	parameter: values: mode: "portal"
	expect: error: =~"values.mode portal: this addon installs a hub"
}

"values mode hub is accepted": test.#AddonRender & _a & {
	parameter: values: mode: "hub"
	expect: components: velaux: properties: values: mode: "hub"
}

// --- exposure ---

"domain makes an nginx Ingress, with TLS from secretName": test.#AddonRender & _a & {
	parameter: {domain: "velaux.example.com", secretName: "velaux-tls"}
	expect: components: velaux: properties: values: {domain: "velaux.example.com", secretName: "velaux-tls", gatewayDriver: "nginx"}
}

"gatewayDriver traefik picks the Ingress class": test.#AddonRender & _a & {
	parameter: {domain: "velaux.example.com", gatewayDriver: "traefik"}
	expect: components: velaux: properties: values: gatewayDriver: "traefik"
}

"serviceType and nodePort reach the Service": test.#AddonRender & _a & {
	parameter: {serviceType: "NodePort", nodePort: 30080}
	expect: components: velaux: properties: values: {serviceType: "NodePort", nodePort: 30080}
}

"a node port outside the cluster's range is refused": test.#AddonRender & _a & {
	parameter: {serviceType: "NodePort", nodePort: 8000}
	expect: error: =~"8000"
}

"serviceTLS serves https": test.#AddonRender & _a & {
	parameter: serviceTLS: true
	expect: components: velaux: properties: values: serviceTLS: true
}

// --- pods ---

"replicas, resources and placement reach the server's pod": test.#AddonRender & _a & {
	parameter: {
		replicas: 2
		resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}
		nodeSelector: role: "platform"
		tolerations: [{key: "platform", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
	}
	expect: components: velaux: properties: values: {
		replicas: 2
		resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: memory: "512Mi"}
		nodeSelector: role: "platform"
		tolerations: [{key: "platform", operator: "Exists", effect: "NoSchedule"}]
		affinity: nodeAffinity: requiredDuringSchedulingIgnoredDuringExecution: nodeSelectorTerms: [{matchExpressions: [{key: "zone", operator: "In", values: ["a"]}]}]
	}
}

"refuses no replicas": test.#AddonRender & _a & {
	parameter: replicas: 0
	expect: error: =~"replicas"
}

"refuses a CPU amount that isn't one": test.#AddonRender & _a & {
	parameter: resources: requests: cpu: "lots"
	expect: error: =~"lots"
}

"repo mirrors the image, a trailing slash dropped, and pull secrets go with it": test.#AddonRender & _a & {
	parameter: {repo: "registry.example.com/", imagePullSecrets: ["mirror"]}
	expect: components: velaux: properties: values: {repo: "registry.example.com", imagePullSecrets: ["mirror"]}
}

"serviceAccountName from the 1.x addon still names the ServiceAccount": test.#AddonRender & _a & {
	parameter: serviceAccountName: "velaux-sa"
	expect: components: velaux: properties: values: serviceAccountName: "velaux-sa"
}

// --- the shared install ---

"values win over a parameter, and reach the chart beside the rest": test.#AddonRender & _a & {
	parameter: {replicas: 2, values: {replicas: 3, podLabels: team: "platform"}}
	expect: components: velaux: properties: values: {replicas: 3, podLabels: team: "platform", dbType: "kubeapi"}
}

"chartInstall false installs nothing, not even the admin Job": test.#AddonRender & _a & {
	parameter: chartInstall: false
	expect: {
		components: velaux?:                _|_
		components: "velaux-admin-access"?: _|_
		application: spec: components: [] @exact()
	}
}

"installs with Flux": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: {
		plan: scenarios: flux: true
		plan: dependencies: [{name: "fluxcd", version: ">=4.0.0"}] @contains()
		components: velaux: {
			type: "k8s-objects"
			dependsOn: ["velaux-admin-access", =~"^velaux-admin-"] @exact()
			properties: objects: [{kind: "HelmRelease", spec: {chart: spec: version: "1.12.0", values: {mode: "hub", initAdminSecret: "velaux-admin"}}}] @contains()
		}
	}
}

"installs with Argo CD": test.#AddonRender & _a & {
	parameter: installWith: "argo"
	expect: {
		plan: scenarios: argo: true
		plan: dependencies: [{name: "argocd", version: ">=1.0.0"}] @contains()
		components: velaux: {
			type: "k8s-objects"
			properties: objects: [{kind: "Application", spec: source: {chart: "velaux", targetRevision: "1.12.0"}}] @contains()
		}
	}
}

"a chart range within 1.x is taken": test.#AddonRender & _a & {
	parameter: version: "~1.12.0"
	expect: components: velaux: properties: chart: version: "~1.12.0"
}

"a prerelease is taken exactly, which retires velaux-prerelease": test.#AddonRender & _a & {
	parameter: version: "1.13.0-alpha.1"
	expect: components: velaux: properties: chart: version: "1.13.0-alpha.1"
}

"refuses a chart before 1.12.0": test.#AddonRender & _a & {
	parameter: version: "1.9.5"
	expect: error: =~"1\\.9\\.5"
}

"refuses VelaUX 2.x, which this addon knows nothing of": test.#AddonRender & _a & {
	parameter: version: "2.0.0"
	expect: error: =~"2\\.0\\.0"
}

"a chart mirror moves the repository": test.#AddonRender & _a & {
	parameter: chart: repoURL: "https://charts.example.com/mirror"
	expect: components: velaux: properties: chart: repoURL: "https://charts.example.com/mirror"
}

"the generated admin's email is one VelaUX takes, a top-level domain of 2 to 4 letters": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: =~"^velaux-admin-[0-9a-f]"
		properties: cmd: [_, _, =~"--from-literal=email=[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,4} "]
	}] @contains()
}

// --- adopting what VelaUX 1.x made ---

"marks the 1.x addon's objects for the chart's release before the chart installs, by name": test.#AddonRender & _a & {
	expect: application: spec: components: [{
		name: "velaux-adopt-access"
		properties: objects: [
			{kind: "Role", rules: [
				{resources: ["deployments"], resourceNames: ["velaux-server"], verbs: ["get", "patch"]},
				{resources: ["services"], resourceNames: ["velaux-server"], verbs: ["get", "patch"]},
				{resources: ["serviceaccounts"], resourceNames: ["kubevela-ux"], verbs: ["get", "patch"]},
			] @exact()},
			{kind: "ClusterRole", rules: [
				{resources: ["namespaces"], resourceNames: ["kubevela"], verbs: ["get", "patch"]},
				{resources: ["clusterrolebindings"], resourceNames: ["kubevela:ux:admin"], verbs: ["get", "delete"]},
			] @exact()},
		] @contains()
	}, {
		name: =~"^velaux-adopt-[0-9a-f]{10}$"
		dependsOn: ["velaux-adopt-access"]
		properties: env: [{name: "RELEASE", value: "velaux"}, {name: "STORE", value: "kubevela"}] @contains()
	}] @contains()
}

"the adopt Job runs as nobody on a read-only root, keeps its scratch in memory, and its pods go with it": test.#AddonRender & _a & {
	expect: application: spec: {
		components: [{
			name: =~"^velaux-adopt-[0-9a-f]{10}$"
			properties: image: =~"@sha256:"
			traits: [{type: "service-account", properties: name: "velaux-adopt"}, {type: "json-patch", properties: operations: [
				{path: "/spec/backoffLimit"},
				{path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534}},
				{path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}},
				{path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: medium: "Memory"}]},
				{path: "/spec/template/spec/containers/0/volumeMounts"},
			] @exact()}] @exact()
		}] @contains()
		policies: [{name: "velaux-adopt-clean-up", type: "garbage-collect", properties: rules: [{
			selector: {componentNames: ["velaux-adopt-access", =~"^velaux-adopt-[0-9a-f]{10}$"], resourceTypes: ["Job"]}
			propagation: "cascading"
		}]}] @contains()
	}
}

"marks a named store's namespace, and none on a database": test.#AddonRender & _a & {
	parameter: database: "velaux-records"
	expect: application: spec: components: [{name: =~"^velaux-adopt-[0-9a-f]{10}$", properties: env: [{name: "STORE", value: "velaux-records"}] @contains()}] @contains()
}

"marks no namespace on a database": test.#AddonRender & _a & {
	parameter: {dbType: "mongodb", dbURLSecret: name: "velaux-db"}
	expect: application: spec: components: [{name: =~"^velaux-adopt-[0-9a-f]{10}$", properties: env: [{name: "STORE", value: ""}] @contains()}, {
		name: "velaux-adopt-access"
		properties: objects: [{kind: "ClusterRole", rules: [{resources: ["clusterrolebindings"], resourceNames: ["kubevela:ux:admin"], verbs: ["get", "delete"]}] @exact()}] @contains()
	}] @contains()
}

"marks objects for a release named by releaseName": test.#AddonRender & _a & {
	parameter: releaseName: "ux"
	expect: application: spec: components: [{name: =~"^velaux-adopt-[0-9a-f]{10}$", properties: env: [{name: "RELEASE", value: "ux"}] @contains()}] @contains()
}

"marks nothing when Flux or Argo CD installs the chart": test.#AddonRender & _a & {
	parameter: installWith: "flux"
	expect: application: spec: components: [{name: =~"^velaux-adopt"}] @contains() @not()
}
