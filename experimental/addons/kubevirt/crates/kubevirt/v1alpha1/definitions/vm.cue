import (
	"list"
	"strings"
)

vm: {
	type:        "component"
	alias:       "Virtual Machine"
	description: "A KubeVirt VirtualMachine: a VM sized by an instancetype or by CPU and memory, booting from a container image, a golden image, an imported image or a volume claim, with cloud-init and SSH keys from Secrets. Removing the component deletes the VM and the disks it made."
	attributes: {
		workload: {
			definition: {
				apiVersion: "kubevirt.io/v1"
				kind:       "VirtualMachine"
			}
			type: "virtualmachines.kubevirt.io"
		}
		status: {
			// Healthy when Ready, or, run to Halted, once stopped.
			healthPolicy: #"""
				$s: *context.output.status | {}
				$conds: *$s.conditions | []
				$ready: len([for c in $conds if c.type == "Ready" if c.status == "True" {c}]) > 0
				$halted: (*context.output.spec.runStrategy | "") == "Halted"
				$stopped: (*$s.printableStatus | "") == "Stopped"
				isHealth: ($halted && $stopped) || (!$halted && $ready)
				"""#
			customStatus: #"""
				import "strings"

				$s: *context.output.status | {}
				$conds: *$s.conditions | []
				$status: *$s.printableStatus | "Pending"
				$kvm: [for c in $conds if c.message != _|_ if strings.Contains(c.message, "devices.kubevirt.io/kvm") {c}]
				$restart: [for c in $conds if c.type == "RestartRequired" if c.status == "True" {c}]
				// Failure is true when KubeVirt can't make what the VM needs, such as its disks; the rest say why they're false.
				$failure: [for c in $conds if c.type == "Failure" if c.status == "True" if c.message != _|_ {c}]
				$failing: [for c in $failure {c}, for c in $conds if c.type != "RestartRequired" if c.type != "Failure" if c.status == "False" if c.message != _|_ if c.message != "" {c}]
				message: [
					if len($kvm) > 0 {"No node here offers KVM: enable the kubevirt addon with emulation=true on this cluster, or place the VM where KVM is"},
					if len($restart) > 0 {"\($status): restart it to apply the last change"},
					if len($failure) > 0 {"\($status): \($failure[0].message)"},
					if $status == "Running" || $status == "Stopped" {$status},
					if len($failing) > 0 {"\($status): \($failing[0].message)"},
					$status,
				][0]
				"""#
			details: #"""
				$s: *context.output.status | {}
				$conds: *$s.conditions | []
				status: *$s.printableStatus | "Pending"
				ready: "\(len([for c in $conds if c.type == "Ready" if c.status == "True" {c}]) > 0)"
				runStrategy: *context.output.spec.runStrategy | ""
				restartRequired: "\(len([for c in $conds if c.type == "RestartRequired" if c.status == "True" {c}]) > 0)"
				"""#
		}
	}
}

template: {
	let Name = context.name
	let Boot = parameter.boot
	let Disks = [if parameter.disks != _|_ for d in parameter.disks {d}]
	let Init = parameter.cloudInit
	let Keys = [if parameter.sshKeys != _|_ for k in parameter.sshKeys {k}]

	// #Storage is a DataVolume's storage: CDI fills in the access mode and volume mode from the class's StorageProfile.
	// It takes a disk's parameters, whatever else they hold.
	#Storage: {
		size: string
		storageClass?: string
		accessModes?: [...string]
		out: {
			resources: requests: storage: size
			if storageClass != _|_ {storageClassName: storageClass}
			if accessModes != _|_ {"accessModes": accessModes}
		}
		...
	}

	// The boot disk's DataVolume, for the branches that make one.
	let RootDV = [
		if Boot.dataSource != _|_ {
			metadata: name: "\(Name)-rootdisk"
			spec: {
				sourceRef: {
					kind: "DataSource"
					name: Boot.dataSource.name
					if Boot.dataSource.namespace != _|_ {namespace: Boot.dataSource.namespace}
				}
				storage: (#Storage & Boot.dataSource).out
			}
		},
		if Boot.import != _|_ {
			let I = Boot.import
			metadata: name: "\(Name)-rootdisk"
			spec: {
				source: {
					if strings.HasPrefix(I.url, "docker://") {
						registry: {
							url: I.url
							if I.secretRef != _|_ {secretRef: I.secretRef}
						}
					}
					if !strings.HasPrefix(I.url, "docker://") {
						http: {
							url: I.url
							if I.secretRef != _|_ {secretRef: I.secretRef}
						}
					}
				}
				storage: (#Storage & {size: I.size, if I.storageClass != _|_ {storageClass: I.storageClass}}).out
			}
		},
	]
	let RootVolume = [
		if Boot.containerDisk != _|_ {containerDisk: image: Boot.containerDisk.image},
		if Boot.pvc != _|_ {persistentVolumeClaim: claimName: Boot.pvc.claimName},
		{dataVolume: name: "\(Name)-rootdisk"},
	][0]

	// cloud-init: what the user gave, or an empty one where SSH keys need it to reach the guest.
	let InitVolume = [
		if Init != _|_ if Init.userDataSecret != _|_ {
			secretRef: name: Init.userDataSecret
			if Init.networkDataSecret != _|_ {networkDataSecretRef: name: Init.networkDataSecret}
		},
		if Init != _|_ if Init.userData != _|_ {
			userData: Init.userData
			if Init.networkDataSecret != _|_ {networkDataSecretRef: name: Init.networkDataSecret}
		},
		if Init != _|_ if Init.networkDataSecret != _|_ {
			userData: "#cloud-config\n"
			networkDataSecretRef: name: Init.networkDataSecret
		},
		if len(Keys) > 0 {userData: "#cloud-config\n"},
	]

	// cloud-init keys that set a password, at any depth: a value there lands in the Application and the ResourceTracker.
	let PasswordKey = "(?m)^[ \t-]*(password|passwd|chpasswd|hashed_passwd|plain_text_passwd)[ \t]*:"

	errs: [
		if parameter.size.instancetype == _|_ if parameter.size.resources == _|_ {
			"size: name an instancetype, or set CPU and memory in resources"
		},
		if Init != _|_ if Init.userData != _|_ if Init.userDataSecret != _|_ {
			"cloudInit: set userData or userDataSecret, not both"
		},
		if Init != _|_ if Init.userData != _|_ if Init.userData =~ PasswordKey {
			"cloudInit.userData sets a password, which would be kept in the Application and the ResourceTracker in plain text: put this cloud-init in a Secret, under the key userdata, and name it in cloudInit.userDataSecret"
		},
		for i, d in Disks if list.Contains([for x in list.Slice(Disks, 0, i) {x.name}], d.name) {
			"disks: \(d.name) is listed twice"
		},
	]

	output: {
		apiVersion: "kubevirt.io/v1"
		kind:       "VirtualMachine"
		metadata: {
			name: Name
			if parameter.labels != _|_ {labels: parameter.labels}
		}
		spec: {
			runStrategy: parameter.runStrategy
			if parameter.size.instancetype != _|_ {
				instancetype: {
					name: parameter.size.instancetype.name
					kind: [if parameter.size.instancetype.kind == "namespace" {"VirtualMachineInstancetype"}, "VirtualMachineClusterInstancetype"][0]
				}
			}
			if parameter.preference != _|_ {
				preference: {
					name: parameter.preference.name
					kind: [if parameter.preference.kind == "namespace" {"VirtualMachinePreference"}, "VirtualMachineClusterPreference"][0]
				}
			}
			let Templates = [for d in RootDV {d}, for d in Disks {
				metadata: name: "\(Name)-\(d.name)"
				spec: {
					source: blank: {}
					storage: (#Storage & d).out
				}
			}]
			if len(Templates) > 0 {dataVolumeTemplates: Templates}
			template: {
				metadata: labels: {
					if parameter.labels != _|_ {parameter.labels}
				}
				spec: {
					domain: {
						devices: {
							disks: [
								{name: "rootdisk", disk: bus: "virtio"},
								for d in Disks {name: d.name, disk: bus: "virtio"},
								if len(InitVolume) > 0 {name: "cloudinitdisk", disk: bus: "virtio"},
							]
							interfaces: [{name: "default", masquerade: {}}]
						}
						if parameter.size.resources != _|_ {
							cpu: cores: parameter.size.resources.cpu
							memory: guest: parameter.size.resources.memory
						}
					}
					networks: [{name: "default", pod: {}}]
					volumes: [
						{name: "rootdisk", RootVolume},
						for d in Disks {name: d.name, dataVolume: name: "\(Name)-\(d.name)"},
						if len(InitVolume) > 0 {name: "cloudinitdisk", cloudInitNoCloud: InitVolume[0]},
					]
					if len(Keys) > 0 {
						accessCredentials: [for k in Keys {
							sshPublicKey: {
								source: secret: secretName: k.secret
								propagationMethod: noCloud: {}
							}
						}]
					}
					if parameter.evictionStrategy != _|_ {evictionStrategy: parameter.evictionStrategy}
					if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
					if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
				}
			}
		}
	}

	parameter: {
		// +usage=Whether KubeVela keeps the VM running: Always restarts it whenever it stops; RerunOnFailure restarts it only after a failure; Once runs it until it stops; Manual leaves starting and stopping to virtctl; Halted keeps it stopped. KubeVela puts this back at every check, so stop a VM by setting Halted here, not with virtctl stop
		// +ui:label=Run Strategy
		runStrategy: *"Always" | "RerunOnFailure" | "Once" | "Manual" | "Halted"
		// +usage=How big the VM is: an instancetype, such as u1.small, or CPU and memory of its own
		// +ui:label=Size
		// +ui:oneOf
		size: close({
			// +usage=An instancetype setting CPU and memory, such as u1.small or u1.medium from the kubevirt addon's common instancetypes
			// +ui:label=Instancetype
			instancetype: close({
				// +usage=The instancetype's name, such as u1.small
				// +ui:label=Name
				// +ui:placeholder=u1.small
				name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
				// +usage=cluster for one every namespace can use, namespace for one in the VM's own namespace
				// +ui:label=Kind
				kind: *"cluster" | "namespace"
			})
		}) | close({
			// +usage=CPU and memory of the VM's own
			// +ui:label=CPU and Memory
			resources: close({
				// +usage=Virtual CPU cores
				// +ui:label=CPU Cores
				cpu: *1 | int & >=1
				// +usage=Guest memory, such as 2Gi
				// +ui:label=Memory
				// +ui:type=Memory
				memory: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			})
		})
		// +usage=A preference setting devices, firmware and the like for the guest OS, such as fedora, ubuntu or cirros from the common preferences
		// +ui:label=Preference
		preference?: close({
			// +usage=The preference's name, such as fedora
			// +ui:label=Name
			// +ui:placeholder=fedora
			name: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
			// +usage=cluster for one every namespace can use, namespace for one in the VM's own namespace
			// +ui:label=Kind
			kind: *"cluster" | "namespace"
		})
		// +usage=What the VM boots from: a container image, a golden image, an image imported into a disk of its own, or an existing volume claim
		// +ui:label=Boot Disk
		// +ui:oneOf
		boot: close({
			// +usage=A disk image in a container image, read fresh at every start: nothing written survives a restart
			// +ui:label=Container Disk
			containerDisk: close({
				// +usage=The container image holding the disk, such as quay.io/containerdisks/fedora:latest
				// +ui:label=Image
				// +ui:placeholder=quay.io/containerdisks/fedora:latest
				image: string & !=""
			})
		}) | close({
			// +usage=A copy of a golden image, such as one a golden-image component keeps current, as the VM's own disk. Needs CDI
			// +ui:label=Golden Image
			dataSource: close({
				// +usage=The DataSource's name: a golden-image component's name
				// +ui:label=Name
				name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				// +usage=Its namespace. Default: the VM's own
				// +ui:label=Namespace
				namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
				// +usage=Size of the VM's disk, at least the image's, such as 20Gi
				// +ui:label=Size
				// +ui:type=Memory
				size: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				// +usage=StorageClass of the disk. Default: the cluster's default
				// +ui:label=Storage Class
				storageClass?: string
				// +usage=Access modes of the disk, where the StorageClass's StorageProfile doesn't give them
				// +ui:advanced
				// +ui:label=Access Modes
				accessModes?: [...("ReadWriteOnce" | "ReadWriteMany" | "ReadOnlyMany" | "ReadWriteOncePod")]
			})
		}) | close({
			// +usage=An image imported once into a disk of the VM's own, from a registry (docker://) or a URL (https://). Needs CDI
			// +ui:label=Import
			import: close({
				// +usage=Where the image is: docker://quay.io/containerdisks/fedora:latest, or an https:// URL of a qcow2, raw or iso file
				// +ui:label=URL
				// +ui:placeholder=docker://quay.io/containerdisks/fedora:latest
				url: =~"^(docker|https?)://"
				// +usage=Size of the VM's disk, at least the image's, such as 20Gi
				// +ui:label=Size
				// +ui:type=Memory
				size: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
				// +usage=StorageClass of the disk. Default: the cluster's default
				// +ui:label=Storage Class
				storageClass?: string
				// +usage=A Secret in the VM's namespace with the registry's or the server's credentials, under the keys accessKeyId and secretKey
				// +ui:advanced
				// +ui:label=Credentials Secret
				secretRef?: string
			})
		}) | close({
			// +usage=An existing PersistentVolumeClaim holding a bootable disk
			// +ui:label=Volume Claim
			pvc: close({
				// +usage=The claim's name, in the VM's namespace
				// +ui:label=Claim Name
				claimName: string & !=""
			})
		})
		// +usage=Empty data disks, beside the boot disk. Needs CDI
		// +ui:label=Data Disks
		// +ui:rowKey=name
		// +ui:itemLabel=name
		disks?: [...{
			// +usage=The disk's name, which its DataVolume is named after (the VM's name, a dash, then this)
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & !="rootdisk" & !="cloudinitdisk"
			// +usage=Its size, such as 10Gi
			// +ui:label=Size
			// +ui:type=Memory
			size: =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass of the disk. Default: the cluster's default
			// +ui:label=Storage Class
			storageClass?: string
			// +usage=Access modes of the disk, where the StorageClass's StorageProfile doesn't give them
			// +ui:advanced
			// +ui:label=Access Modes
			accessModes?: [...("ReadWriteOnce" | "ReadWriteMany" | "ReadOnlyMany" | "ReadWriteOncePod")]
		}]
		// +usage=cloud-init for the guest's first boot. Keep anything secret in userDataSecret: inline userData is refused when it sets a password
		// +ui:label=Cloud-init
		cloudInit?: {
			// +usage=cloud-init user data, such as #cloud-config with packages and files. Refused when it sets a password (password, passwd, chpasswd): use userDataSecret for that
			// +ui:label=User Data
			// +ui:type=TextArea
			userData?: string
			// +usage=A Secret in the VM's namespace holding the user data under the key userdata, in place of userData
			// +ui:label=User Data Secret
			userDataSecret?: string
			// +usage=A Secret in the VM's namespace holding cloud-init network data under the key networkdata
			// +ui:advanced
			// +ui:label=Network Data Secret
			networkDataSecret?: string
		}
		// +usage=SSH public keys put into the guest by cloud-init, each from a Secret in the VM's namespace whose every key holds a public key
		// +ui:label=SSH Keys
		// +ui:rowKey=secret
		// +ui:itemLabel=secret
		sshKeys?: [...{
			// +usage=The Secret's name
			// +ui:label=Secret
			secret: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}]
		// +usage=What happens to the VM when its node is drained: LiveMigrate moves it, and refuses the drain where it can't; LiveMigrateIfPossible moves it where it can and stops it otherwise; None stops it; External leaves it to another controller. Default: the cluster's, set in the kubevirt addon's overrides
		// +ui:advanced
		// +ui:label=Eviction Strategy
		evictionStrategy?: "LiveMigrate" | "LiveMigrateIfPossible" | "None" | "External"
		// +usage=Labels on the VM and its pod, such as those an expose trait or a NetworkPolicy selects on
		// +ui:advanced
		// +ui:label=Labels
		labels?: [string]: string
		// +usage=Run the VM only on nodes with these labels
		// +ui:advanced
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the VM tolerates
		// +ui:advanced
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key; leave empty with operator Exists to tolerate every taint
			key?: string
			// +usage=Equal matches the taint's value; Exists matches any value
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			value?: string
			// +usage=Taint effect to tolerate; leave empty for every effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=With effect NoExecute, how long the VM stays on a node after the taint appears
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
	}
}
