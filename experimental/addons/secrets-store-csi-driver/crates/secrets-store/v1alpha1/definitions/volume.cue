import (
	"encoding/yaml"
	"list"
	"strings"
)

volume: {
	type:        "trait"
	description: "Mounts secrets from OpenBao, Azure Key Vault, AWS, Google Secret Manager or another provider into the component's containers as files, through the Secrets Store CSI Driver. Writes a SecretProviderClass of names and paths only, or mounts an existing one: the provider fetches the values when the pod starts, as the pod's own service account."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		// A new volume changes the pod template, so the pods roll.
		podDisruptive: true
		// A SecretProviderClass has no status, and a trait's status sees only its own outputs, not the pods whose
		// mounts fail: so it says what it set.
		status: {
			customStatus: #"""
				import "strings"

				_source: parameter.source
				_path: [if strings.TrimSuffix(*parameter.mountPath | "/mnt/secrets-store", "/") != "" {strings.TrimSuffix(*parameter.mountPath | "/mnt/secrets-store", "/")}, "/"][0]
				_files: [
					if _source.openbao != _|_ for o in _source.openbao.objects {o.name},
					if _source.azure != _|_ for o in _source.azure.objects {*o.alias | o.name},
					if _source.aws != _|_ for o in _source.aws.objects {*o.alias | o.name},
					if _source.gcp != _|_ for o in _source.gcp.objects {o.path},
				]
				_provider: [for k, v in _source if k != "custom" {k}, for k, v in _source if k == "custom" {v.provider}][0]
				_secrets: [for s in *parameter.secrets | [] {s.name}]
				message: strings.Join([
					if _source.existing != _|_ {"Mounts the class \(_source.existing.class) at \(_path)"},
					if _source.existing == _|_ if _source.custom != _|_ {"Mounts from \(_provider) at \(_path)"},
					if _source.existing == _|_ if _source.custom == _|_ if len(_files) == 1 {"Mounts 1 object from \(_provider) at \(_path)"},
					if _source.existing == _|_ if _source.custom == _|_ if len(_files) != 1 {"Mounts \(len(_files)) objects from \(_provider) at \(_path)"},
					if len(_secrets) == 1 {"the driver writes Secret \(_secrets[0])"},
					if len(_secrets) > 1 {"the driver writes Secrets \(strings.Join(_secrets, ", "))"},
				], "; ")
				"""#
			details: #"""
				import "strings"

				$source: parameter.source
				$files: [
					if $source.openbao != _|_ for o in $source.openbao.objects {o.name},
					if $source.azure != _|_ for o in $source.azure.objects {*o.alias | o.name},
					if $source.aws != _|_ for o in $source.aws.objects {*o.alias | o.name},
					if $source.gcp != _|_ for o in $source.gcp.objects {o.path},
				]
				$secrets: [for s in *parameter.secrets | [] {s.name}]
				if $source.existing == _|_ {
					provider: [for k, v in $source if k != "custom" {k}, for k, v in $source if k == "custom" {v.provider}][0]
					class: "\(context.name)-secrets"
				}
				if $source.existing != _|_ {class: $source.existing.class}
				if len($files) > 0 {objects: strings.Join($files, ",")}
				mountPath: [if strings.TrimSuffix(*parameter.mountPath | "/mnt/secrets-store", "/") != "" {strings.TrimSuffix(*parameter.mountPath | "/mnt/secrets-store", "/")}, "/"][0]
				if len($secrets) > 0 {secrets: strings.Join($secrets, ",")}
				"""#
		}
	}
}

template: {
	let S = parameter.source
	let Class = [if S.existing != _|_ {S.existing.class}, "\(context.name)-secrets"][0]
	let Path = strings.TrimSuffix(parameter.mountPath, "/")

	// Files are the file names the source's objects mount as, where the provider takes a list of them.
	let Files = [
		if S.openbao != _|_ for o in S.openbao.objects {o.name},
		if S.azure != _|_ for o in S.azure.objects {[if o.alias != _|_ {o.alias}, o.name][0]},
		if S.aws != _|_ for o in S.aws.objects {[if o.alias != _|_ {o.alias}, o.name][0]},
		if S.gcp != _|_ for o in S.gcp.objects {o.path},
	]
	let Provider = [
		if S.openbao != _|_ {"openbao"},
		if S.azure != _|_ {"azure"},
		if S.aws != _|_ {"aws"},
		if S.gcp != _|_ {"gcp"},
		if S.custom != _|_ {S.custom.provider},
		"",
	][0]
	// Each provider's parameters, as its own parser reads them: plain strings, lists as YAML text.
	let Parameters = {
		if S.openbao != _|_ {
			roleName: S.openbao.role
			if S.openbao.authPath != _|_ {openbaoAuthMountPath: S.openbao.authPath}
			if S.openbao.address != _|_ {openbaoAddress: S.openbao.address}
			objects: yaml.Marshal([for o in S.openbao.objects {
				objectName: o.name
				if o.key != _|_ {secretPath: "secret/data/apps/\(context.namespace)/\(o.key)"}
				if o.key == _|_ if o.path != _|_ {secretPath: o.path}
				if o.field != _|_ {secretKey: o.field}
			}])
		}
		if S.azure != _|_ {
			keyvaultName: S.azure.vaultName
			tenantId:     S.azure.tenantId
			if S.azure.identity == "workload" if S.azure.clientId != _|_ {clientID: S.azure.clientId}
			if S.azure.identity == "vm" {
				useVMManagedIdentity: "true"
				if S.azure.clientId != _|_ {userAssignedIdentityID: S.azure.clientId}
			}
			// AAD Pod Identity is retired.
			usePodIdentity: "false"
			// The provider reads a list of YAML documents under array.
			objects: yaml.Marshal({array: [for o in S.azure.objects {yaml.Marshal({
				objectName: o.name
				objectType: o.type
				if o.alias != _|_ {objectAlias: o.alias}
				if o.version != _|_ {objectVersion: o.version}
			})}]})
		}
		if S.aws != _|_ {
			if S.aws.region != _|_ {region: S.aws.region}
			if S.aws.podIdentity {usePodIdentity: "true"}
			objects: yaml.Marshal([for o in S.aws.objects {
				objectName: o.name
				objectType: o.type
				if o.alias != _|_ {objectAlias: o.alias}
				if o.version != _|_ {objectVersion: o.version}
			}])
		}
		if S.gcp != _|_ {
			secrets: yaml.Marshal([for o in S.gcp.objects {resourceName: o.name, path: o.path}])
		}
		if S.custom != _|_ {S.custom.parameters}
	}
	let Secrets = *parameter.secrets | []
	let SecretObjects = [for s in Secrets {
		secretName: s.name
		type:       s.type
		if s.labels != _|_ {labels: s.labels}
		data: [for k in s.keys {key: k.key, objectName: k.object}]
	}]

	// The source's problems, which every provider would refuse at mount time, when the pod is already waiting on it.
	let SourceErrors = [
		for k in ["openbao", "azure", "aws", "gcp"] if S[k] != _|_ if len(S[k].objects) == 0 {
			"source.\(k).objects is empty: name at least one secret to mount"
		},
		for i, f in Files if list.Contains(list.Slice(Files, 0, i), f) {
			"two objects would both be the file \(f): give each its own name or alias"
		},
		for f in Files if f =~ "/" {
			[if S.gcp != _|_ {"\(f) is not a file name: give it a path with no slash"}, "\(f) is not a file name: give it an alias with no slash"][0]
		},
		for f in Files if f == "" || f == "." || f == ".." {"\(f) is not a file name"},
		if S.openbao != _|_ for o in S.openbao.objects if o.key != _|_ && o.path != _|_ {
			"source.openbao: object \(o.name) names both key and path: give one"
		},
		if S.openbao != _|_ for o in S.openbao.objects if o.key == _|_ && o.path == _|_ {
			"source.openbao: object \(o.name) names no key or path: give one"
		},
		if S.azure != _|_ if S.azure.identity == "workload" && S.azure.clientId == _|_ {
			"source.azure: workload identity needs clientId, the client ID of the managed identity or app registration the service account is federated with"
		},
		if S.custom != _|_ for k, _ in S.custom.parameters if strings.ToLower(k) =~ "(password|passwd|secret|token|accesskey|apikey|privatekey|credentials?)$" {
			"source.custom.parameters.\(k) looks like a credential, which would land in the Application: put it in a Secret and name it in nodePublishSecret"
		},
		for s in Secrets for k in s.keys if S.custom == _|_ && S.existing == _|_ if !list.Contains(Files, k.object) {
			"secrets: \(s.name)'s key \(k.key) reads \(k.object), which isn't one of the objects mounted: \(strings.Join(Files, ", "))"
		},
	]

	if S.existing == _|_ {
		outputs: "secret-provider-class": {
			apiVersion: "secrets-store.csi.x-k8s.io/v1"
			kind:       "SecretProviderClass"
			metadata: name: Class
			spec: {
				provider:   Provider
				parameters: Parameters
				if len(SecretObjects) > 0 {secretObjects: SecretObjects}
			}
		}
	}

	// A CronJob's pod template is in its job template.
	let Pod = {
		if context.output.kind == "CronJob" {context.output.spec.jobTemplate.spec.template.spec}
		if context.output.kind != "CronJob" {context.output.spec.template.spec}
	}
	let Have = [for c in Pod.containers {c.name}]
	let Picked = [for n in Have if parameter.containers == _|_ || list.Contains(*parameter.containers | [], n) {n}]
	let Into = {
		// +patchKey=name
		volumes: [{
			name: parameter.volumeName
			csi: {
				driver:   "secrets-store.csi.k8s.io"
				readOnly: true
				volumeAttributes: secretProviderClass: Class
				if parameter.nodePublishSecret != _|_ {nodePublishSecretRef: name: parameter.nodePublishSecret}
			}
		}]
		// +patchKey=name
		containers: [for n in Picked {
			name: n
			// +patchKey=name
			volumeMounts: [{name: parameter.volumeName, mountPath: Path, readOnly: true}]
		}]
	}

	patch: {
		if context.output.kind == "CronJob" {spec: jobTemplate: spec: template: spec: Into}
		if context.output.kind != "CronJob" {spec: template: spec: Into}
	}

	errs: [
		for e in SourceErrors {e},
		if Path == "" {"mountPath / would hide the container's whole filesystem: give a directory of its own"},
		if S.existing != _|_ if len(Secrets) > 0 {
			"secrets go on the class itself with an existing class: set them where \(S.existing.class) is written"
		},
		for n in *parameter.containers | [] if !list.Contains(Have, n) {
			"containers names \(n), which the workload hasn't got: it has \(strings.Join(Have, ", "))"
		},
	]

	parameter: {
		// +usage=Where the secrets come from: one provider, and what to read from it. Names, paths and identities only, never a value
		// +ui:label=Source
		// +ui:oneOf
		source: close({
			// +usage=OpenBao, through its CSI provider (the addon's providers.openbao). The pod signs in as its own service account
			// +ui:label=OpenBao
			openbao: {
				// +usage=Role the pod's service account signs in with. Default: apps, the openbao addon's role, which any service account may use and which reads only its own namespace's folder
				// +ui:label=Role
				// +ui:placeholder=apps
				role: *"apps" | =~"^[-_.a-zA-Z0-9]+$"
				// +usage=Secrets to mount, one file each
				// +ui:label=Objects
				// +ui:rowKey=name
				objects: [...{
					// +usage=File name in the mount path
					// +ui:label=File
					// +ui:placeholder=password
					name: string
					// +usage=Secret in the namespace's own folder of the openbao addon's store: db reads secret/data/apps/shop/db for a pod in shop. Give key or path
					// +ui:label=Key
					// +ui:placeholder=db
					key?: =~"^[^/][-_./a-zA-Z0-9]*$"
					// +usage=The secret's full API path, for any other layout, such as kv/data/team/db in a key-value store version 2. Give key or path
					// +ui:label=Path
					// +ui:placeholder=kv/data/team/db
					path?: =~"^[^/][-_./a-zA-Z0-9]*$"
					// +usage=Field of the secret to write to the file. Leave empty for the whole secret as JSON
					// +ui:label=Field
					// +ui:placeholder=password
					field?: string
				}]
				// +usage=Mount path of the Kubernetes sign-in method in OpenBao. Default: kubernetes
				// +ui:advanced
				// +ui:label=Auth Path
				// +ui:placeholder=kubernetes
				authPath?: =~"^[-_./a-zA-Z0-9]+$"
				// +usage=OpenBao's address, for this volume alone. Default: the provider's, the addon's providers.openbao.address
				// +ui:advanced
				// +ui:label=Address
				// +ui:placeholder=https://openbao.example.com:8200
				address?: =~"^https?://"
			}
		}) | close({
			// +usage=Azure Key Vault, through the Azure provider (the addon's providers.azure)
			// +ui:label=Azure Key Vault
			azure: {
				// +usage=Name of the key vault
				// +ui:label=Vault Name
				// +ui:placeholder=shop-kv
				vaultName: =~"^[a-zA-Z0-9-]{3,24}$"
				// +usage=ID of the Microsoft Entra tenant the key vault is in
				// +ui:label=Tenant ID
				// +ui:placeholder=00000000-0000-0000-0000-000000000000
				tenantId: string
				// +usage=What the provider signs in to Azure as: workload, the pod's service account federated with a managed identity or app registration (Microsoft Entra Workload ID); or vm, the node's managed identity
				// +ui:label=Identity
				// +ui:optionLabel=workload:Workload Identity
				// +ui:optionLabel=vm:VM Managed Identity
				identity: *"workload" | "vm"
				// +usage=Client ID of the identity. With workload, required: the managed identity or app registration the service account is federated with. With vm, a user-assigned identity on the node, or empty for the node's system-assigned one
				// +ui:label=Client ID
				// +ui:placeholder=00000000-0000-0000-0000-000000000000
				clientId?: string
				// +usage=Secrets, keys and certificates to mount, one file each
				// +ui:label=Objects
				// +ui:rowKey=name
				objects: [...{
					// +usage=Name of the object in the key vault, and the file's, unless alias names it
					// +ui:label=Name
					// +ui:placeholder=db-password
					name: =~"^[a-zA-Z0-9-]+$"
					// +usage=What the object is: a secret, a key (its public key) or a certificate (its public certificate; a certificate's private key is the secret of the same name)
					// +ui:label=Type
					// +ui:optionLabel=secret:Secret
					// +ui:optionLabel=key:Key
					// +ui:optionLabel=cert:Certificate
					type: *"secret" | "key" | "cert"
					// +usage=File name, if not the object's
					// +ui:label=Alias
					alias?: string
					// +usage=Version of the object. Leave empty for the current one
					// +ui:advanced
					// +ui:label=Version
					version?: string
				}]
			}
		}) | close({
			// +usage=AWS Secrets Manager or Systems Manager Parameter Store, through the AWS provider (the addon's providers.aws). The pod signs in as its own service account, with IAM roles for service accounts or EKS Pod Identity
			// +ui:label=AWS
			aws: {
				// +usage=AWS region the objects are in. Default: the provider's, the addon's providers.aws.region, else the node's
				// +ui:label=Region
				// +ui:placeholder=eu-west-1
				region?: =~"^[a-z]{2}(-[a-z]+)+-[0-9]+$"
				// +usage=Sign in with EKS Pod Identity rather than IAM roles for service accounts
				// +ui:label=Pod Identity
				podIdentity: *false | bool
				// +usage=Secrets and parameters to mount, one file each
				// +ui:label=Objects
				// +ui:rowKey=name
				objects: [...{
					// +usage=The secret's or parameter's name or ARN, and the file's, unless alias names it. A name with a slash in it, as parameters have, needs an alias
					// +ui:label=Name
					// +ui:placeholder=shop/db
					name: string
					// +usage=Where it is: secretsmanager (Secrets Manager) or ssmparameter (Systems Manager Parameter Store)
					// +ui:label=Type
					// +ui:optionLabel=secretsmanager:Secrets Manager
					// +ui:optionLabel=ssmparameter:Parameter Store
					type: *"secretsmanager" | "ssmparameter"
					// +usage=File name, if not the object's
					// +ui:label=Alias
					// +ui:placeholder=db.json
					alias?: string
					// +usage=Version of the object: a Secrets Manager version ID or a parameter's version number. Leave empty for the current one
					// +ui:advanced
					// +ui:label=Version
					version?: string
				}]
			}
		}) | close({
			// +usage=Google Secret Manager, through Google's provider, which this addon doesn't install: GKE's Secret Manager add-on, or Google's own manifest
			// +ui:label=Google Secret Manager
			gcp: {
				// +usage=Secret versions to mount, one file each
				// +ui:label=Objects
				// +ui:rowKey=path
				objects: [...{
					// +usage=The secret version's resource name
					// +ui:label=Resource Name
					// +ui:placeholder=projects/shop/secrets/db/versions/latest
					name: =~"^projects/"
					// +usage=File name in the mount path
					// +ui:label=File
					// +ui:placeholder=db-password
					path: string
				}]
			}
		}) | close({
			// +usage=Any other provider by name, such as akeyless or conjur, with its own parameters as its documentation gives them. Nothing checks them but for credentials, which go in nodePublishSecret
			// +ui:advanced
			// +ui:label=Other Provider
			custom: {
				// +usage=The provider's name, as it registers with the driver
				// +ui:label=Provider
				// +ui:placeholder=akeyless
				provider: =~"^[-_a-z0-9]+$"
				// +usage=The SecretProviderClass parameters, as text
				// +ui:label=Parameters
				parameters: [string]: string
			}
		}) | close({
			// +usage=A SecretProviderClass already in the namespace, such as a secrets-store/v1alpha1/class component's
			// +ui:label=Existing Class
			existing: {
				// +usage=Its name
				// +ui:label=Class
				// +ui:placeholder=shop-db
				class: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			}
		})
		// +usage=Directory the objects are mounted in, read-only, one file each. Default: /mnt/secrets-store. The whole directory is mounted, so with the addon's rotation on, a changed secret reaches running pods
		// +ui:label=Mount Path
		// +ui:placeholder=/mnt/secrets-store
		mountPath: *"/mnt/secrets-store" | =~"^/"
		// +usage=Name of the volume in the pod. Default: secrets-store. Two volumes on one component need two names
		// +ui:advanced
		// +ui:label=Volume Name
		// +ui:placeholder=secrets-store
		volumeName: *"secrets-store" | =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=Containers that get it. Leave empty for every container; init containers never do
		// +ui:advanced
		// +ui:label=Containers
		containers?: [...string]
		// +usage=Secret in this namespace holding the provider's own credentials, for a provider that doesn't sign in as the pod, such as Akeyless or an Azure service principal. Label it secrets-store.csi.k8s.io/used=true
		// +ui:advanced
		// +ui:label=Node Publish Secret
		// +ui:optionsFrom=secrets
		nodePublishSecret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=Kubernetes Secrets for the driver to write from the volume's objects, for environment variables and anything else that reads a Secret. Needs the addon's syncSecret, without which the driver may not write them. A Secret is there only while a pod mounts the class, and goes with the last one
		// +ui:advanced
		// +ui:label=Secrets
		// +ui:rowKey=name
		secrets?: [...{
			// +usage=Name of the Secret
			// +ui:label=Name
			// +ui:placeholder=shop-db
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			// +usage=Type of the Secret. Default: Opaque
			// +ui:label=Type
			// +ui:optionLabel=Opaque:Opaque
			// +ui:optionLabel=kubernetes.io/tls:TLS
			// +ui:optionLabel=kubernetes.io/dockerconfigjson:Docker Config
			// +ui:optionLabel=kubernetes.io/basic-auth:Basic Auth
			type: *"Opaque" | "kubernetes.io/tls" | "kubernetes.io/dockerconfigjson" | "kubernetes.io/basic-auth"
			// +usage=Labels on the Secret
			// +ui:label=Labels
			labels?: [string]: string
			// +usage=The Secret's keys, each from one mounted object
			// +ui:label=Keys
			// +ui:rowKey=key
			keys: [...{
				// +usage=Key in the Secret
				// +ui:label=Key
				// +ui:placeholder=DB_PASSWORD
				key: =~"^[-._a-zA-Z0-9]+$"
				// +usage=The object it holds, by its file name
				// +ui:label=Object
				// +ui:placeholder=password
				object: string
			}]
		}]
	}
}
