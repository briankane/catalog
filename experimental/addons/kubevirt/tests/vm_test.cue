import "vela/test"

_vm: {
	definition: "../crates/kubevirt/v1alpha1/definitions/vm"
	context: {name: "web", namespace: "apps"}
}

_small: size: instancetype: name: "u1.small"
_cirros: boot: containerDisk: image: "quay.io/kubevirt/cirros-container-disk-demo:v1.10.0"

"a VM from a container disk, sized by a cluster instancetype, kept running": test.#ComponentRender & _vm & {
	parameter: _small & _cirros
	expect: output: {
		apiVersion: "kubevirt.io/v1"
		kind:       "VirtualMachine"
		metadata: {name: "web", labels: tier?: _|_}
		spec: {
			runStrategy: "Always"
			instancetype: {name: "u1.small", kind: "VirtualMachineClusterInstancetype"} @exact()
			preference?:          _|_
			dataVolumeTemplates?: _|_
			template: spec: {
				domain: {
					devices: {
						disks: [{name: "rootdisk", disk: bus: "virtio"}] @exact()
						interfaces: [{name: "default", masquerade: {}}] @exact()
					}
					cpu?:    _|_
					memory?: _|_
				}
				networks: [{name: "default", pod: {}}] @exact()
				volumes: [{name: "rootdisk", containerDisk: image: "quay.io/kubevirt/cirros-container-disk-demo:v1.10.0"}] @exact()
				accessCredentials?: _|_
			}
		}
	}
}

"CPU and memory of its own in place of an instancetype": test.#ComponentRender & _vm & {
	parameter: _cirros & {size: resources: {cpu: 2, memory: "2Gi"}}
	expect: output: spec: {
		instancetype?: _|_
		template: spec: domain: {cpu: cores: 2, memory: guest: "2Gi"}
	}
}

"a namespaced instancetype and preference": test.#ComponentRender & _vm & {
	parameter: _cirros & {
		size: instancetype: {name: "web-large", kind: "namespace"}
		preference: {name: "fedora"}
	}
	expect: output: spec: {
		instancetype: {name: "web-large", kind: "VirtualMachineInstancetype"}
		preference: {name: "fedora", kind: "VirtualMachineClusterPreference"}
	}
}

"refuses a VM with both an instancetype and resources": test.#ComponentRender & _vm & {
	parameter: _cirros & {size: {instancetype: name: "u1.small", resources: memory: "1Gi"}}
	expect: error: _
}

"refuses a VM with no size": test.#ComponentRender & _vm & {
	parameter: _cirros
	expect: error: =~"size: name an instancetype, or set CPU and memory in resources"
}

"a golden image boots a disk of the VM's own, cloned from the DataSource": test.#ComponentRender & _vm & {
	parameter: _small & {boot: dataSource: {name: "fedora", namespace: "images", size: "20Gi", storageClass: "local-path"}}
	expect: output: spec: {
		dataVolumeTemplates: [{
			metadata: name: "web-rootdisk"
			spec: {
				sourceRef: {kind: "DataSource", name: "fedora", namespace: "images"} @exact()
				storage: {resources: requests: storage: "20Gi", storageClassName: "local-path", accessModes?: _|_} @exact()
			}
		}] @exact()
		template: spec: volumes: [{name: "rootdisk", dataVolume: name: "web-rootdisk"}] @exact()
	}
}

"a registry import, its credentials by Secret": test.#ComponentRender & _vm & {
	parameter: _small & {boot: import: {url: "docker://quay.io/containerdisks/fedora:42", size: "10Gi", secretRef: "quay-pull"}}
	expect: output: spec: dataVolumeTemplates: [{
		metadata: name: "web-rootdisk"
		spec: source: {registry: {url: "docker://quay.io/containerdisks/fedora:42", secretRef: "quay-pull"} @exact(), http?: _|_}
	}] @exact()
}

"an https import comes over http": test.#ComponentRender & _vm & {
	parameter: _small & {boot: import: {url: "https://example.com/disk.qcow2", size: "10Gi"}}
	expect: output: spec: dataVolumeTemplates: [{spec: source: {http: url: "https://example.com/disk.qcow2", registry?: _|_}}]
}

"refuses an import from an unknown scheme": test.#ComponentRender & _vm & {
	parameter: _small & {boot: import: {url: "s3://bucket/disk.img", size: "10Gi"}}
	expect: error: _
}

"an existing claim boots as is, with no DataVolume": test.#ComponentRender & _vm & {
	parameter: _small & {boot: pvc: claimName: "legacy-root"}
	expect: output: spec: {
		dataVolumeTemplates?: _|_
		template: spec: volumes: [{name: "rootdisk", persistentVolumeClaim: claimName: "legacy-root"}] @exact()
	}
}

"refuses two boot sources": test.#ComponentRender & _vm & {
	parameter: _small & {boot: {containerDisk: image: "x", pvc: claimName: "y"}}
	expect: error: _
}

"data disks are blank DataVolumes named after the VM, attached after the boot disk": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {disks: [{name: "data", size: "5Gi"}, {name: "logs", size: "1Gi", accessModes: ["ReadWriteOnce"]}]}
	expect: output: spec: {
		dataVolumeTemplates: [
			{metadata: name: "web-data", spec: {source: blank: {}, storage: {resources: requests: storage: "5Gi"} @exact()}},
			{metadata: name: "web-logs", spec: storage: accessModes: ["ReadWriteOnce"]},
		] @exact()
		template: spec: {
			domain: devices: disks: [{name: "rootdisk"}, {name: "data"}, {name: "logs"}] @exact()
			volumes: [{name: "rootdisk"}, {name: "data", dataVolume: name: "web-data"}, {name: "logs", dataVolume: name: "web-logs"}] @exact()
		}
	}
}

"refuses a data disk listed twice": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {disks: [{name: "data", size: "5Gi"}, {name: "data", size: "1Gi"}]}
	expect: error: =~"disks: data is listed twice"
}

"refuses a data disk named as a disk the VM makes itself": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {disks: [{name: "cloudinitdisk", size: "5Gi"}]}
	expect: error: _
}

"cloud-init from a Secret, with network data": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: {userDataSecret: "web-init", networkDataSecret: "web-net"}}
	expect: output: spec: template: spec: {
		domain: devices: disks: [{name: "rootdisk"}, {name: "cloudinitdisk", disk: bus: "virtio"}] @exact()
		volumes: [{name: "rootdisk"}, {name: "cloudinitdisk", cloudInitNoCloud: {secretRef: name: "web-init", networkDataSecretRef: name: "web-net"} @exact()}] @exact()
	}
}

"inline cloud-init with no password goes into the VM": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: userData: "#cloud-config\npackages: [nginx]\n"}
	expect: output: spec: template: spec: volumes: [_, {name: "cloudinitdisk", cloudInitNoCloud: {userData: "#cloud-config\npackages: [nginx]\n"} @exact()}] @exact()
}

"refuses inline cloud-init setting password, pointing at userDataSecret": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: userData: "#cloud-config\npassword: hunter2\n"}
	expect: error: =~"cloudInit.userData sets a password.*userDataSecret"
}

"refuses inline cloud-init setting chpasswd, pointing at userDataSecret": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: userData: "#cloud-config\nchpasswd:\n  expire: false\n"}
	expect: error: =~"cloudInit.userData sets a password.*userDataSecret"
}

"refuses inline cloud-init setting a user's passwd, pointing at userDataSecret": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: userData: "#cloud-config\nusers:\n  - name: fedora\n    passwd: $6$abc\n"}
	expect: error: =~"cloudInit.userData sets a password.*userDataSecret"
}

"refuses inline cloud-init setting a user's hashed_passwd, pointing at userDataSecret": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: userData: "#cloud-config\nusers:\n  - name: fedora\n    hashed_passwd: $6$abc\n"}
	expect: error: =~"cloudInit.userData sets a password.*userDataSecret"
}

"refuses inline cloud-init setting a user's plain_text_passwd, pointing at userDataSecret": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: userData: "#cloud-config\nusers:\n  - name: fedora\n    plain_text_passwd: hunter2\n"}
	expect: error: =~"cloudInit.userData sets a password.*userDataSecret"
}

"a password mentioned in a comment or a value is no password key": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: userData: "#cloud-config\n# no password here\nwrite_files:\n  - path: /etc/motd\n    content: the password is in vault\n"}
	expect: output: spec: template: spec: volumes: [_, {name: "cloudinitdisk"}] @exact()
}

"refuses userData beside userDataSecret": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: {userData: "#cloud-config\n", userDataSecret: "web-init"}}
	expect: error: =~"set userData or userDataSecret, not both"
}

"SSH keys come from Secrets through cloud-init, which they add where none is set": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {sshKeys: [{secret: "alice-key"}, {secret: "bob-key"}]}
	expect: output: spec: template: spec: {
		volumes: [_, {name: "cloudinitdisk", cloudInitNoCloud: {userData: "#cloud-config\n"} @exact()}] @exact()
		accessCredentials: [
			{sshPublicKey: {source: secret: secretName: "alice-key", propagationMethod: noCloud: {}}},
			{sshPublicKey: {source: secret: secretName: "bob-key", propagationMethod: noCloud: {}}},
		] @exact()
	}
}

"SSH keys keep the cloud-init given": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {cloudInit: userDataSecret: "web-init", sshKeys: [{secret: "alice-key"}]}
	expect: output: spec: template: spec: volumes: [_, {name: "cloudinitdisk", cloudInitNoCloud: {secretRef: name: "web-init"} @exact()}] @exact()
}

"runStrategy, eviction, labels and placement pass through": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {
		runStrategy:      "Halted"
		evictionStrategy: "LiveMigrate"
		labels: {tier: "web"}
		nodeSelector: {kvm: "true"}
		tolerations: [{key: "kvm", operator: "Exists", effect: "NoSchedule"}]
	}
	expect: output: {
		metadata: labels: tier: "web"
		spec: {
			runStrategy: "Halted"
			template: {
				metadata: labels: {tier: "web"} @exact()
				spec: {
					evictionStrategy: "LiveMigrate"
					nodeSelector: {kvm: "true"} @exact()
					tolerations: [{key: "kvm", operator: "Exists", effect: "NoSchedule"}] @exact()
				}
			}
		}
	}
}

"refuses an unknown runStrategy": test.#ComponentRender & _vm & {
	parameter: _small & _cirros & {runStrategy: "Paused"}
	expect: error: _
}

_cond: {ready: {type: "Ready", status: "True"}, notReady: {type: "Ready", status: "False", message: "VMI does not exist"}}

"healthy when running and Ready": test.#ComponentStatus & _vm & {
	parameter: _small & _cirros
	observed: output: status: {printableStatus: "Running", conditions: [_cond.ready]}
	expect: {
		healthy: true
		message: "Running"
		details: {status: "Running", ready: "true", runStrategy: "Always", restartRequired: "false"}
	}
}

"not healthy while it starts, saying why": test.#ComponentStatus & _vm & {
	parameter: _small & _cirros
	observed: output: status: {printableStatus: "Starting", conditions: [{type: "Ready", status: "False", message: "virt-launcher pod is pulling its image"}]}
	expect: {healthy: false, message: "Starting: virt-launcher pod is pulling its image"}
}

"not healthy before KubeVirt reports on it": test.#ComponentStatus & _vm & {
	parameter: _small & _cirros
	observed: output: {}
	expect: {healthy: false, message: "Pending"}
}

"names the missing KVM when no node can take it": test.#ComponentStatus & _vm & {
	parameter: _small & _cirros
	observed: output: status: {
		printableStatus: "ErrorUnschedulable"
		conditions: [{type: "PodScheduled", status: "False", message: "0/1 nodes are available: 1 Insufficient devices.kubevirt.io/kvm."}]
	}
	expect: {healthy: false, message: =~"^No node here offers KVM: enable the kubevirt addon with emulation=true"}
}

"a Halted VM is healthy once stopped": test.#ComponentStatus & _vm & {
	parameter: _small & _cirros & {runStrategy: "Halted"}
	observed: output: status: {printableStatus: "Stopped", conditions: [_cond.notReady]}
	expect: {healthy: true, message: "Stopped", details: runStrategy: "Halted"}
}

"a Halted VM is not healthy while it still runs": test.#ComponentStatus & _vm & {
	parameter: _small & _cirros & {runStrategy: "Halted"}
	observed: output: status: {printableStatus: "Stopping", conditions: [_cond.ready]}
	expect: healthy: false
}

"a stopped VM that should run is not healthy": test.#ComponentStatus & _vm & {
	parameter: _small & _cirros
	observed: output: status: {printableStatus: "Stopped", conditions: [_cond.notReady]}
	expect: {healthy: false, message: "Stopped"}
}

"says when a change waits on a restart": test.#ComponentStatus & _vm & {
	parameter: _small & _cirros
	observed: output: status: {printableStatus: "Running", conditions: [_cond.ready, {type: "RestartRequired", status: "True", message: "a non-live-updatable field was changed"}]}
	expect: {healthy: true, message: "Running: restart it to apply the last change", details: restartRequired: "true"}
}

"says why KubeVirt can't make the VM's disks": test.#ComponentStatus & _vm & {
	parameter: _small & {boot: dataSource: {name: "fedora", namespace: "images", size: "20Gi"}}
	observed: output: status: {
		printableStatus: "Stopped"
		conditions: [
			{type: "Ready", status: "False", message: "VMI does not exist"},
			{type: "Failure", status: "True", reason: "FailedCreate", message: "Error encountered while creating DataVolumes: not authorized to create DataVolume"},
		]
	}
	expect: {healthy: false, message: "Stopped: Error encountered while creating DataVolumes: not authorized to create DataVolume"}
}
